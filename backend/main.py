from fastapi import FastAPI, HTTPException
from fastapi.middleware.cors import CORSMiddleware
import docker
import sqlite3
import hashlib
import secrets
import time
import os
import threading
import logging
from contextlib import contextmanager
from pydantic import BaseModel, Field
from typing import Optional

logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
logger = logging.getLogger(__name__)

app = FastAPI(title="Mini-TryHackMe")

_raw_origins = os.environ.get("ALLOWED_ORIGINS", "http://localhost,http://localhost:80,http://127.0.0.1")
ALLOWED_ORIGINS = [o.strip() for o in _raw_origins.split(",") if o.strip()]

app.add_middleware(
    CORSMiddleware,
    allow_origins=ALLOWED_ORIGINS,
    allow_methods=["GET", "POST", "DELETE"],
    allow_headers=["Content-Type"],
)

# Connexion Docker — compatible Linux (socket unix) et Windows (named pipe)
import platform
def _make_docker_client():
    if platform.system() == "Windows":
        return docker.DockerClient(base_url="npipe:////./pipe/docker_engine")
    # Dans un container Linux, DOCKER_HOST peut être défini ; sinon socket unix par défaut
    host = os.environ.get("DOCKER_HOST")
    if host:
        return docker.DockerClient(base_url=host)
    return docker.from_env()

DOCKER_CLIENT = _make_docker_client()
DB_PATH = "/data/tryhackme.db"
SESSION_TIMEOUT = 3600  # 1h
TTYD_BASE_PORT = 7700
ROOM_IMAGES = {
    "web-vuln": "mini-thm-web-vuln",
    "forensics": "mini-thm-forensics",
    "ad-lab": "mini-thm-ad-lab",
}
ROOM_DESCRIPTIONS = {
    "web-vuln": {
        "title": "Web Exploitation",
        "description": "Exploitez des vulnérabilités web classiques : SQLi, XSS, LFI.",
        "category": "Web",
        "difficulty": "Facile",
        "flags_count": 3,
        "hints": [
            {
                "flag": 0,
                "question": "Un fichier caché existe dans la racine du serveur web. Listez les fichiers avec ls -la /var/www/html/",
                "hints": ["Les fichiers cachés commencent par un point (.)", "Essayez : cat /var/www/html/.secret_flag"]
            },
            {
                "flag": 1,
                "question": "La page de recherche est vulnérable à l'injection SQL. Accédez au site web sur le port 80.",
                "hints": ["Essayez : ' OR 1=1 --", "Il existe une table 'secret' dans la base de données", "UNION SELECT flag FROM secret --"]
            },
            {
                "flag": 2,
                "question": "Un flag est caché dans les en-têtes HTTP ou les cookies de la page principale.",
                "hints": ["Ouvrez les DevTools (F12) → onglet Application → Cookies", "Cherchez le cookie 'admin_flag'"]
            }
        ]
    },
    "forensics": {
        "title": "Digital Forensics",
        "description": "Analysez des artefacts numériques pour retrouver des preuves cachées.",
        "category": "Forensics",
        "difficulty": "Moyen",
        "flags_count": 2,
        "hints": [
            {
                "flag": 0,
                "question": "Analysez le binaire service_binary dans ~/challenge/",
                "hints": ["Utilisez la commande : strings service_binary", "Cherchez une chaîne au format THM{...}"]
            },
            {
                "flag": 1,
                "question": "Un flag est encodé dans le fichier system.log",
                "hints": ["Cherchez les lignes avec grep 'DEBUG' system.log", "Décodez avec : echo 'VALEUR' | base64 -d"]
            }
        ]
    },
    "ad-lab": {
        "title": "Active Directory Lab",
        "description": "Compromettez un environnement Active Directory simulé.",
        "category": "AD / Network",
        "difficulty": "Difficile",
        "flags_count": 4,
        "hints": [
            {
                "flag": 0,
                "question": "Énumérez les partages SMB disponibles sur localhost",
                "hints": ["Essayez : smbclient -L //localhost -N", "Accédez au partage public : smbclient //localhost/public -N"]
            },
            {
                "flag": 1,
                "question": "Des credentials sont cachés dans le partage public. Utilisez-les pour accéder au partage HR.",
                "hints": ["Lisez le fichier notice.txt dans le partage public", "Essayez : smbclient //localhost/hr -U jdupont"]
            },
            {
                "flag": 2,
                "question": "Accédez au partage IT avec le bon compte.",
                "hints": ["Le compte mmartin a accès au partage IT", "Mot de passe dans les fichiers RH"]
            },
            {
                "flag": 3,
                "question": "Trouvez et utilisez les credentials admin pour accéder au partage admin.",
                "hints": ["Le compte admin_svc a accès au partage admin", "Cherchez le mot de passe dans le partage IT"]
            }
        ]
    },
}

def init_db():
    os.makedirs("/data", exist_ok=True)
    conn = sqlite3.connect(DB_PATH)
    c = conn.cursor()
    c.execute("""
        CREATE TABLE IF NOT EXISTS sessions (
            id TEXT PRIMARY KEY,
            username TEXT NOT NULL,
            room_id TEXT NOT NULL,
            container_id TEXT,
            container_name TEXT,
            flag_secret TEXT NOT NULL,
            ttyd_port INTEGER,
            created_at REAL,
            expires_at REAL,
            status TEXT DEFAULT 'starting'
        )
    """)
    c.execute("""
        CREATE TABLE IF NOT EXISTS flag_submissions (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            session_id TEXT,
            flag_index INTEGER,
            submitted_flag TEXT,
            correct INTEGER,
            submitted_at REAL
        )
    """)
    c.execute("""
        CREATE TABLE IF NOT EXISTS solved_flags (
            session_id TEXT,
            flag_index INTEGER,
            solved_at REAL,
            PRIMARY KEY (session_id, flag_index)
        )
    """)
    conn.commit()
    conn.close()

@contextmanager
def get_db():
    conn = sqlite3.connect(DB_PATH)
    conn.row_factory = sqlite3.Row
    try:
        yield conn
    finally:
        conn.close()

def generate_flag(secret: str, room_id: str, index: int) -> str:
    h = hashlib.sha256(f"{secret}:{room_id}:{index}".encode()).hexdigest()[:16].upper()
    return f"THM{{{h}}}"

def get_free_port():
    with get_db() as db:
        used = {row[0] for row in db.execute("SELECT ttyd_port FROM sessions WHERE status != 'stopped'")}
    for port in range(TTYD_BASE_PORT, TTYD_BASE_PORT + 200):
        if port not in used:
            return port
    raise RuntimeError("No free ports")

def cleanup_expired():
    while True:
        time.sleep(60)
        try:
            with get_db() as db:
                expired = db.execute(
                    "SELECT id, container_id FROM sessions WHERE expires_at < ? AND status != 'stopped'",
                    (time.time(),)
                ).fetchall()
            for row in expired:
                try:
                    c = DOCKER_CLIENT.containers.get(row["container_id"])
                    c.stop(timeout=5)
                    c.remove()
                except Exception as ce:
                    logger.warning("Could not stop container %s: %s", row["container_id"], ce)
                with get_db() as db:
                    db.execute("UPDATE sessions SET status='stopped' WHERE id=?", (row["id"],))
                    db.commit()
        except Exception as e:
            logger.error("Cleanup error: %s", e)

threading.Thread(target=cleanup_expired, daemon=True).start()

# --- Models ---
class StartSessionRequest(BaseModel):
    username: str = Field(..., min_length=1, max_length=32, pattern=r"^[a-zA-Z0-9_-]+$")
    room_id: str

class FlagSubmitRequest(BaseModel):
    session_id: str
    flag: str
    flag_index: int = 0

# --- Routes ---
@app.on_event("startup")
def startup():
    init_db()

@app.get("/api/rooms")
def list_rooms():
    return [{"id": k, **v} for k, v in ROOM_DESCRIPTIONS.items()]

@app.post("/api/sessions")
def start_session(req: StartSessionRequest):
    if req.room_id not in ROOM_IMAGES:
        raise HTTPException(404, "Room inconnue")

    session_id = secrets.token_hex(12)
    flag_secret = secrets.token_hex(16)
    ttyd_port = get_free_port()
    container_name = f"thm-{req.username}-{req.room_id}-{session_id[:6]}"
    now = time.time()

    # Flags pour cette session
    num_flags = ROOM_DESCRIPTIONS[req.room_id]["flags_count"]
    flags_env = {f"FLAG_{i}": generate_flag(flag_secret, req.room_id, i) for i in range(num_flags)}

    env_vars = {
        "SESSION_ID": session_id,
        "ROOM_ID": req.room_id,
        "USERNAME": req.username,
        "TTYD_PORT": str(ttyd_port),
        **flags_env,
    }

    try:
        container = DOCKER_CLIENT.containers.run(
            ROOM_IMAGES[req.room_id],
            name=container_name,
            detach=True,
            remove=False,
            environment=env_vars,
            ports={f"{ttyd_port}/tcp": ttyd_port},
            network_mode="bridge",
            mem_limit="512m",
            cpu_period=100000,
            cpu_quota=50000,  # 50% CPU max
            cap_drop=["ALL"],
            cap_add=["NET_BIND_SERVICE", "CHOWN", "SETUID", "SETGID"],
            security_opt=["no-new-privileges:true"],
            labels={"tryhackme": "true", "session": session_id},
        )
    except docker.errors.ImageNotFound:
        raise HTTPException(400, "Image Docker introuvable. Buildez les images d'abord.")
    except Exception as e:
        logger.error("Docker error starting session: %s", e)
        raise HTTPException(500, "Erreur lors du démarrage de la session.")

    with get_db() as db:
        db.execute(
            "INSERT INTO sessions VALUES (?,?,?,?,?,?,?,?,?,?)",
            (session_id, req.username, req.room_id, container.id,
             container_name, flag_secret, ttyd_port, now, now + SESSION_TIMEOUT, "running")
        )
        db.commit()

    return {
        "session_id": session_id,
        "ttyd_url": f"/console/{session_id}",
        "ttyd_port": ttyd_port,
        "expires_at": now + SESSION_TIMEOUT,
        "flags_count": num_flags,
    }

@app.get("/api/sessions")
def list_sessions(username: Optional[str] = None):
    with get_db() as db:
        if username:
            rows = db.execute(
                "SELECT * FROM sessions WHERE username=? AND status != 'stopped' ORDER BY created_at DESC",
                (username,)
            ).fetchall()
        else:
            rows = db.execute(
                "SELECT * FROM sessions WHERE status != 'stopped' ORDER BY created_at DESC"
            ).fetchall()
    return [{k: v for k, v in dict(r).items() if k != "flag_secret"} for r in rows]

@app.get("/api/sessions/{session_id}")
def get_session(session_id: str):
    with get_db() as db:
        row = db.execute("SELECT * FROM sessions WHERE id=?", (session_id,)).fetchone()
    if not row:
        raise HTTPException(404, "Session introuvable")
    s = {k: v for k, v in dict(row).items() if k != "flag_secret"}
    # Solved flags
    with get_db() as db:
        solved = db.execute(
            "SELECT flag_index FROM solved_flags WHERE session_id=?", (session_id,)
        ).fetchall()
    s["solved_flags"] = [r["flag_index"] for r in solved]
    return s

@app.post("/api/sessions/{session_id}/reset")
def reset_session(session_id: str):
    with get_db() as db:
        row = db.execute("SELECT * FROM sessions WHERE id=?", (session_id,)).fetchone()
    if not row:
        raise HTTPException(404, "Session introuvable")

    # Stop & remove old container
    try:
        c = DOCKER_CLIENT.containers.get(row["container_id"])
        c.stop(timeout=5)
        c.remove()
    except Exception as e:
        logger.warning("Could not stop container during reset %s: %s", row["container_id"], e)

    # Restart
    num_flags = ROOM_DESCRIPTIONS[row["room_id"]]["flags_count"]
    flags_env = {f"FLAG_{i}": generate_flag(row["flag_secret"], row["room_id"], i) for i in range(num_flags)}
    env_vars = {
        "SESSION_ID": session_id,
        "ROOM_ID": row["room_id"],
        "USERNAME": row["username"],
        "TTYD_PORT": str(row["ttyd_port"]),
        **flags_env,
    }

    try:
        container = DOCKER_CLIENT.containers.run(
            ROOM_IMAGES[row["room_id"]],
            name=row["container_name"] + "_r",
            detach=True,
            remove=False,
            environment=env_vars,
            ports={f"{row['ttyd_port']}/tcp": row["ttyd_port"]},
            network_mode="bridge",
            mem_limit="512m",
            cpu_period=100000,
            cpu_quota=50000,
            cap_drop=["ALL"],
            cap_add=["NET_BIND_SERVICE", "CHOWN", "SETUID", "SETGID"],
            security_opt=["no-new-privileges:true"],
            labels={"tryhackme": "true", "session": session_id},
        )
    except Exception as e:
        logger.error("Docker error resetting session: %s", e)
        raise HTTPException(500, "Erreur lors du reset de la session.")

    with get_db() as db:
        db.execute(
            "UPDATE sessions SET container_id=?, container_name=?, status='running', expires_at=? WHERE id=?",
            (container.id, row["container_name"] + "_r", time.time() + SESSION_TIMEOUT, session_id)
        )
        db.execute("DELETE FROM solved_flags WHERE session_id=?", (session_id,))
        db.commit()

    return {"status": "reset", "session_id": session_id}

@app.delete("/api/sessions/{session_id}")
def destroy_session(session_id: str):
    with get_db() as db:
        row = db.execute("SELECT * FROM sessions WHERE id=?", (session_id,)).fetchone()
    if not row:
        raise HTTPException(404, "Session introuvable")

    try:
        c = DOCKER_CLIENT.containers.get(row["container_id"])
        c.stop(timeout=5)
        c.remove()
    except Exception:
        pass

    with get_db() as db:
        db.execute("UPDATE sessions SET status='stopped' WHERE id=?", (session_id,))
        db.commit()

    return {"status": "destroyed"}

@app.post("/api/flags/submit")
def submit_flag(req: FlagSubmitRequest):
    with get_db() as db:
        row = db.execute(
            "SELECT * FROM sessions WHERE id=? AND status='running'", (req.session_id,)
        ).fetchone()
    if not row:
        raise HTTPException(404, "Session introuvable ou expirée")

    expected = generate_flag(row["flag_secret"], row["room_id"], req.flag_index)
    correct = req.flag.strip() == expected
    now = time.time()

    with get_db() as db:
        db.execute(
            "INSERT INTO flag_submissions (session_id, flag_index, submitted_flag, correct, submitted_at) VALUES (?,?,?,?,?)",
            (req.session_id, req.flag_index, req.flag.strip(), int(correct), now)
        )
        if correct:
            db.execute(
                "INSERT OR IGNORE INTO solved_flags VALUES (?,?,?)",
                (req.session_id, req.flag_index, now)
            )
        db.commit()

    # Score
    with get_db() as db:
        solved_count = db.execute(
            "SELECT COUNT(*) FROM solved_flags WHERE session_id=?", (req.session_id,)
        ).fetchone()[0]

    total = ROOM_DESCRIPTIONS[row["room_id"]]["flags_count"]
    return {
        "correct": correct,
        "message": "Correct ! Flag validé." if correct else "Mauvais flag, réessayez.",
        "solved": solved_count,
        "total": total,
    }

@app.get("/api/health")
def health():
    try:
        DOCKER_CLIENT.ping()
        docker_ok = True
    except Exception:
        docker_ok = False
    return {"status": "ok", "docker": docker_ok}

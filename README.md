# Mini-TryHackMe — Documentation

## Vue d'ensemble

Plateforme de rooms cyber (style TryHackMe) basée sur Docker.  
Chaque session lance un container isolé avec des flags uniques injectés dynamiquement.

## Prérequis

- **OS** : Linux (Ubuntu 22.04 recommandé), macOS (Docker Desktop)
- **Docker CE** ≥ 24.0 + Docker Compose v2
- **RAM** : 4 Go minimum (2 Go pour la plateforme + ~512 Mo par room active)
- **Ports libres** : 80, 8000, 7700–7900

## Installation rapide

```bash
git clone <repo> mini-tryhackme
cd mini-tryhackme
chmod +x install.sh build-rooms.sh
./install.sh
```

Accès : **http://localhost**

## Architecture

```
Browser → Nginx (port 80) → Frontend HTML/JS
                          → Backend FastAPI (port 8000)
                              ↓ Docker SDK
                          Room containers (web-vuln, forensics, ad-lab)
                              ↓ ttyd (ports 7700-7900)
                          Console web shell dans le navigateur
```

## Rooms disponibles

### web-vuln (Web Exploitation)
- **Difficulté** : Facile
- **Flags** : 3
- **Services** : Apache + PHP, SQLite
- **Vulnérabilités** : SQLi, File Upload, Header secrets
- **Accès** : Shell bash + serveur web sur port 80

| # | Emplacement | Technique |
|---|------------|-----------|
| 0 | `/var/www/html/.secret_flag` | Enumération fichiers cachés |
| 1 | Base SQLite table `secret` | SQL Injection |
| 2 | Cookie `admin_flag` | Inspection HTTP |

### forensics (Digital Forensics)
- **Difficulté** : Moyen
- **Flags** : 2
- **Services** : Shell bash + artefacts
- **Outils fournis** : strings, xxd, file, base64, python3

| # | Emplacement | Technique |
|---|------------|-----------|
| 0 | `service_binary` (strings) | Analyse binaire |
| 1 | `system.log` (base64) | Décodage base64 |

### ad-lab (Active Directory Lab)
- **Difficulté** : Difficile
- **Flags** : 4
- **Services** : Samba (SMB), shell bash
- **Comptes** : jdupont, mmartin, admin_svc

| # | Emplacement | Technique |
|---|------------|-----------|
| 0 | Partage `public` | Enum partages anonymes |
| 1 | Partage `hr` (jdupont) | Auth avec credentials trouvés |
| 2 | Partage `it` (mmartin) | Pivot de compte |
| 3 | Partage `admin` (admin_svc) | Escalade complète |

## API Reference

### Rooms
```
GET  /api/rooms                    # Liste des rooms
```

### Sessions
```
POST /api/sessions                 # Créer une session
  Body: { "username": "...", "room_id": "web-vuln" }
  Returns: { session_id, ttyd_port, expires_at, flags_count }

GET  /api/sessions?username=...    # Lister les sessions actives
GET  /api/sessions/{id}            # Détail d'une session
POST /api/sessions/{id}/reset      # Reset (container redémarré)
DELETE /api/sessions/{id}          # Détruire la session
```

### Flags
```
POST /api/flags/submit
  Body: { "session_id": "...", "flag": "THM{...}", "flag_index": 0 }
  Returns: { correct: bool, message, solved, total }
```

### Santé
```
GET /api/health                    # Status + docker ping
```

## Ajouter une nouvelle room

### 1. Créer le dossier
```bash
mkdir -p rooms/ma-room
```

### 2. Créer le Dockerfile
```dockerfile
FROM ubuntu:22.04
ENV DEBIAN_FRONTEND=noninteractive
RUN apt-get update && apt-get install -y ttyd bash && rm -rf /var/lib/apt/lists/*
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh
CMD ["/entrypoint.sh"]
```

### 3. Créer l'entrypoint
L'entrypoint reçoit via variables d'environnement :
- `FLAG_0`, `FLAG_1`, ... `FLAG_N` : flags uniques générés par la plateforme
- `SESSION_ID`, `USERNAME`, `ROOM_ID`, `TTYD_PORT`

```bash
#!/bin/bash
# Injecter les flags dans les artefacts
echo "$FLAG_0" > /home/player/secret.txt
# ...setup des services...
exec ttyd --port "$TTYD_PORT" --credential "player:player" --writable bash
```

### 4. Enregistrer la room dans le backend
Dans `backend/main.py`, ajouter dans `ROOM_IMAGES` et `ROOM_DESCRIPTIONS` :
```python
ROOM_IMAGES["ma-room"] = "mini-thm-ma-room"
ROOM_DESCRIPTIONS["ma-room"] = {
    "title": "Ma Room",
    "description": "Description...",
    "category": "Catégorie",
    "difficulty": "Facile",  # Facile / Moyen / Difficile
    "flags_count": 2,
}
```

### 5. Builder et redémarrer
```bash
./build-rooms.sh ma-room
docker compose restart backend
```

## Sécurité

### Isolation des containers
- Réseau Docker isolé par container (pas de communication inter-sessions)
- CPU limité à 50% (`cpu_quota=50000`)
- RAM limitée à 512 Mo
- Capabilities réduites : `--cap-drop=ALL` + seules `NET_BIND_SERVICE`, `CHOWN`, `SETUID`, `SETGID`
- `no-new-privileges:true` (empêche l'escalade de privileges)

### Unicité des flags
Chaque flag est généré avec : `SHA256(flag_secret:room_id:index)` où `flag_secret` est un token aléatoire par session. Il est impossible de deviner le flag d'une autre session.

### Nettoyage automatique
- Sessions expirées automatiquement après 1h
- Thread de nettoyage vérifie toutes les 60s
- `docker container remove` automatique à l'expiration

### Rate limiting (Nginx)
- API : 30 requêtes/minute par IP
- Console : 10 connexions/minute par IP

### Recommandations supplémentaires pour la production
1. **HTTPS** : Ajouter Let's Encrypt via Nginx (certbot)
2. **Authentification** : Ajouter JWT ou session cookie pour l'API
3. **Registry privée** : Pousser les images sur une registry Docker privée
4. **Monitoring** : Ajouter Prometheus + Grafana pour les métriques
5. **Réseau rooms** : Utiliser `--network=none` + une network dédiée par room pour les challenges multi-machines
6. **Logs audit** : Activer le logging JSON Nginx et parser avec ELK

## Troubleshooting

**Les containers rooms ne démarrent pas**
```bash
docker compose logs backend       # Voir erreurs API
docker images | grep mini-thm     # Vérifier que les images sont buildées
./build-rooms.sh                  # Rebuilder si besoin
```

**La console ttyd ne s'affiche pas**
- Vérifier que le port ttyd est bien exposé : `docker ps | grep thm-`
- Le navigateur doit pouvoir accéder directement à `localhost:{port}` (pas de blocage firewall)

**Erreur "Image not found"**
```bash
./build-rooms.sh web-vuln  # Builder l'image manquante
```

**Reset de toutes les sessions**
```bash
docker stop $(docker ps -q --filter label=tryhackme=true)
docker rm $(docker ps -aq --filter label=tryhackme=true)
```

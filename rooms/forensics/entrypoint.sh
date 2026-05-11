#!/bin/bash
set -e

FLAG_0="${FLAG_0:-THM{DEFAULT_FLAG_0}}"
FLAG_1="${FLAG_1:-THM{DEFAULT_FLAG_1}}"
TTYD_PORT="${TTYD_PORT:-7700}"

echo "[*] Préparation des artefacts forensics pour session: $SESSION_ID"

mkdir -p /home/player/challenge
cd /home/player/challenge

# --- FLAG 0 : Dans les metadata d'un fichier (strings) ---
cat > /tmp/make_binary.py << PYEOF
import struct, os

flag = "$FLAG_0"
# Créer un faux binaire ELF-like avec le flag caché dans les strings
data = b'\x7fELF'  # Magic ELF
data += b'\x00' * 60  # padding
data += b'This is a compiled application - version 2.4.1\x00'
data += b'Author: CTF Challenge Corp\x00'
data += b'Build date: 2024-01-15\x00'
data += b'\x00' * 32
data += flag.encode() + b'\x00'  # Flag caché ici
data += b'\x00' * 20
data += b'config.dat\x00password_hash\x00debug_mode=false\x00'
data += b'\x00' * 100

with open('/home/player/challenge/service_binary', 'wb') as f:
    f.write(data)
PYEOF
python3 /tmp/make_binary.py

# --- FLAG 1 : Dans un fichier de log encodé base64 ---
FLAG_1_B64=$(echo -n "$FLAG_1" | base64)

cat > /home/player/challenge/system.log << LOGEOF
2024-01-15 08:23:11 [INFO] System startup complete
2024-01-15 08:23:12 [INFO] Loading configuration from /etc/app/config.ini
2024-01-15 08:23:15 [WARN] High memory usage detected: 87%
2024-01-15 09:15:33 [INFO] User 'admin' logged in from 192.168.1.45
2024-01-15 09:16:02 [DEBUG] Session token: dGhpcyBpcyBhIGZha2UgdG9rZW4=
2024-01-15 09:17:45 [INFO] Database backup initiated
2024-01-15 10:22:17 [WARN] Failed login attempt for user 'root' from 10.0.0.5
2024-01-15 10:22:18 [WARN] Failed login attempt for user 'root' from 10.0.0.5
2024-01-15 10:22:19 [WARN] Failed login attempt for user 'root' from 10.0.0.5
2024-01-15 10:22:20 [ERROR] Brute force detected - blocking IP 10.0.0.5
2024-01-15 11:05:44 [INFO] Scheduled task: backup_secrets
2024-01-15 11:05:45 [DEBUG] Secret export: $FLAG_1_B64
2024-01-15 11:05:46 [INFO] Backup completed: /backup/secrets.tar.gz
2024-01-15 12:00:00 [INFO] Daily report generated
2024-01-15 23:59:59 [INFO] System shutdown initiated
LOGEOF

# Créer un README pour le joueur
cat > /home/player/README.txt << 'READMEEOF'
=== DIGITAL FORENSICS CHALLENGE ===

Bienvenue dans ce challenge forensics.

Votre mission : retrouver les 2 flags cachés dans les artefacts suivants.

Fichiers disponibles dans ~/challenge/ :
  - service_binary  : binaire d'une application compromise
  - system.log      : fichier de log du système

Outils disponibles : strings, xxd, file, base64, grep, python3

Indices :
  Flag 0 : Les chaînes de caractères dans un binaire peuvent révéler des secrets...
  Flag 1 : Les logs encodent parfois des données sensibles...

Format des flags : THM{XXXXXXXXXXXXXXXX}

Bonne chance !
READMEEOF

chown -R root:root /home/player/challenge
chmod 644 /home/player/challenge/*
chmod 755 /home/player/challenge

echo "[*] Artefacts créés:"
echo "    FLAG_0 → service_binary (strings)"
echo "    FLAG_1 → system.log (base64)"

echo "[*] Démarrage ttyd sur port $TTYD_PORT"
exec ttyd \
    --port "$TTYD_PORT" \
    --credential "player:player" \
    --writable \
    --cwd /home/player \
    bash

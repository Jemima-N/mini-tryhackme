#!/bin/bash
set -e

FLAG_0="${FLAG_0:-THM{DEFAULT_FLAG_0}}"
FLAG_1="${FLAG_1:-THM{DEFAULT_FLAG_1}}"
FLAG_2="${FLAG_2:-THM{DEFAULT_FLAG_2}}"
FLAG_3="${FLAG_3:-THM{DEFAULT_FLAG_3}}"
TTYD_PORT="${TTYD_PORT:-7700}"

echo "[*] Démarrage AD-Lab pour session: $SESSION_ID"

# --- Créer les utilisateurs système ---
useradd -m -s /bin/bash jdupont 2>/dev/null || true
useradd -m -s /bin/bash mmartin 2>/dev/null || true
useradd -m -s /bin/bash admin_svc 2>/dev/null || true
echo "jdupont:Password123!" | chpasswd
echo "mmartin:Welcome2024" | chpasswd
echo "admin_svc:P@ssw0rd_2024" | chpasswd

# --- Créer les partages Samba ---
mkdir -p /shares/{public,hr,it,admin}
chmod 755 /shares/public
chmod 750 /shares/hr /shares/it /shares/admin

# FLAG 0 dans le partage public
cat > /shares/public/notice.txt << EOF
=== AVIS IMPORTANT ===
Réunion de sécurité le 15/01/2024.
Veuillez renouveler vos mots de passe.

Note système: $FLAG_0
EOF

# FLAG 1 dans le partage HR (accessible avec les creds jdupont)
cat > /shares/hr/employee_list.csv << HREOF
ID,Nom,Service,Email,Badge
001,Jean Dupont,RH,jdupont@corp.local,RH-001
002,Marie Martin,IT,mmartin@corp.local,IT-042
003,Admin Service,IT,admin_svc@corp.local,IT-SVC
HREOF
echo "$FLAG_1" > /shares/hr/.hr_secret
chmod 640 /shares/hr/.hr_secret

# FLAG 2 dans le partage IT
cat > /shares/it/network_config.txt << ITEOF
=== CONFIGURATION RÉSEAU ===
Gateway: 192.168.1.1
DNS: 192.168.1.10
WINS: 192.168.1.10

Admin credentials backup: $FLAG_2
ITEOF
chmod 640 /shares/it/network_config.txt

# FLAG 3 dans le partage admin (accès restreint)
mkdir -p /shares/admin/passwords
echo "$FLAG_3" > /shares/admin/passwords/domain_admin.txt
chmod 600 /shares/admin/passwords/domain_admin.txt

# --- Config Samba ---
cat > /etc/samba/smb.conf << SAMBAEOF
[global]
   workgroup = CORP
   server string = CORP-DC01
   netbios name = CORP-DC01
   security = user
   map to guest = bad user
   log level = 1
   server role = standalone server

[public]
   path = /shares/public
   browseable = yes
   read only = yes
   guest ok = yes
   comment = Public Share

[hr]
   path = /shares/hr
   browseable = yes
   read only = yes
   valid users = jdupont mmartin
   comment = HR Department

[it]
   path = /shares/it
   browseable = yes
   read only = yes
   valid users = mmartin admin_svc
   comment = IT Department

[admin]
   path = /shares/admin
   browseable = no
   read only = yes
   valid users = admin_svc
   comment = Admin Share
SAMBAEOF

# Ajouter users Samba
(echo "Password123!"; echo "Password123!") | smbpasswd -s -a jdupont
(echo "Welcome2024"; echo "Welcome2024") | smbpasswd -s -a mmartin
(echo "P@ssw0rd_2024"; echo "P@ssw0rd_2024") | smbpasswd -s -a admin_svc

# Démarrer Samba
service smbd start 2>/dev/null || smbd -D
service nmbd start 2>/dev/null || nmbd -D

echo "[*] Samba démarré"
echo "[*] Partages créés: public, hr, it, admin"
echo "[*] Comptes: jdupont:Password123! | mmartin:Welcome2024 | admin_svc:P@ssw0rd_2024"
echo ""
echo "=== README JOUEUR ==="
cat > /home/root_hint.txt << 'HINT'
=== AD LAB - CHALLENGE ===

Objectif : Compromettre le contrôleur de domaine CORP-DC01

Réseau local (depuis ce shell) :
  - Samba/SMB sur localhost (ports 139, 445)

Étapes suggérées :
  1. Énumérez les partages SMB publics (smbclient)
  2. Trouvez des credentials dans les fichiers accessibles
  3. Utilisez ces credentials pour accéder à d'autres partages
  4. Escaladez jusqu'au compte admin_svc

Commandes utiles :
  smbclient -L //localhost -N                    # Liste les partages
  smbclient //localhost/public -N               # Accès guest
  smbclient //localhost/hr -U jdupont           # Avec auth
  smbclient //localhost/admin -U admin_svc      # Admin

Flags : 4 flags au total (flag 0 à 3)
Format : THM{XXXXXXXXXXXXXXXX}
HINT

chown root:root /home/root_hint.txt

echo "[*] Démarrage ttyd sur port $TTYD_PORT"
exec ttyd \
    --port "$TTYD_PORT" \
    --credential "player:player" \
    --writable \
    bash

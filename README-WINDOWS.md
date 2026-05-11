# Installation sur Windows

## Prérequis

1. **Docker Desktop** — [Télécharger ici](https://www.docker.com/products/docker-desktop/)
   - Version ≥ 4.x, moteur Linux containers (pas Windows containers)
   - Lancez-le et attendez que l'icône dans la barre système soit verte

2. **Activer l'exposition du daemon Docker** (nécessaire pour que le backend pilote les rooms) :
   - Ouvrez Docker Desktop → **Settings** → **General**
   - Cochez ✅ **"Expose daemon on tcp://localhost:2375 without TLS"**
   - Cliquez **Apply & Restart**

3. **WSL 2** (normalement installé avec Docker Desktop) — aucune action supplémentaire.

## Installation en 1 clic

Double-cliquez sur **`install.bat`**

Le script va :
1. Vérifier Docker Desktop
2. Builder les 3 images de rooms (~5-10 min la première fois)
3. Démarrer le backend et Nginx
4. Ouvrir `http://localhost` dans votre navigateur

## Lancement manuel (si le .bat ne convient pas)

Ouvrez **PowerShell** ou **CMD** dans le dossier du projet :

```powershell
# Builder les rooms
docker build -t mini-thm-web-vuln rooms\web-vuln\
docker build -t mini-thm-forensics rooms\forensics\
docker build -t mini-thm-ad-lab rooms\ad-lab\

# Démarrer la plateforme
docker compose up -d --build

# Vérifier
curl http://localhost:8000/api/health
```

Accès : **http://localhost**

## Commandes utiles

```powershell
docker compose logs -f            # Voir les logs en temps réel
docker compose down               # Arrêter tous les services
docker compose restart backend    # Redémarrer le backend seul

# Lister les rooms actives
docker ps --filter label=tryhackme=true

# Nettoyer toutes les sessions
docker stop $(docker ps -q --filter label=tryhackme=true)
docker rm $(docker ps -aq --filter label=tryhackme=true)
```

## Problèmes courants

| Problème | Solution |
|----------|----------|
| `docker: error during connect` | Lancer Docker Desktop + activer TCP 2375 |
| `Port 80 déjà utilisé` | Arrêter IIS : `net stop w3svc` ou changer le port dans docker-compose.yml |
| `La console ne s'affiche pas` | Autoriser les ports 7700-7900 dans le pare-feu Windows Defender |
| Build très lent | Normal la 1ère fois, les couches Docker sont ensuite en cache |

## Pare-feu Windows (pour les consoles ttyd)

Les consoles s'ouvrent sur les ports 7700–7900. Si elles ne s'affichent pas, autorisez-les :

```powershell
# PowerShell en administrateur
New-NetFirewallRule -DisplayName "Mini-THM ttyd" -Direction Inbound -Protocol TCP -LocalPort 7700-7900 -Action Allow
```

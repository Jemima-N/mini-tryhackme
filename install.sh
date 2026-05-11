#!/bin/bash
# Script d'installation Mini-TryHackMe
# Testé sur Ubuntu 22.04 / Debian 12

set -e
cd "$(dirname "$0")"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
BOLD='\033[1m'
NC='\033[0m'

log()  { echo -e "${BLUE}[*]${NC} $1"; }
ok()   { echo -e "${GREEN}[✓]${NC} $1"; }
warn() { echo -e "${YELLOW}[!]${NC} $1"; }
err()  { echo -e "${RED}[✗]${NC} $1"; exit 1; }
title(){ echo -e "\n${BOLD}${BLUE}=== $1 ===${NC}"; }

title "Mini-TryHackMe — Installation"

# --- Vérifications préalables ---
title "1. Vérifications système"

if ! command -v docker &>/dev/null; then
    err "Docker non installé. Installez Docker CE: https://docs.docker.com/engine/install/"
fi
ok "Docker trouvé: $(docker --version | cut -d' ' -f3)"

if ! docker info &>/dev/null; then
    err "Docker daemon non accessible. Vérifiez: sudo systemctl start docker"
fi
ok "Docker daemon actif"

if ! command -v docker-compose &>/dev/null && ! docker compose version &>/dev/null 2>&1; then
    err "docker-compose non installé."
fi
ok "Docker Compose disponible"

# --- Build des images rooms ---
title "2. Build des images Docker (rooms)"
chmod +x build-rooms.sh
./build-rooms.sh

# --- Démarrage de la plateforme ---
title "3. Démarrage des services"
log "Démarrage backend + nginx..."
docker compose up -d --build

# Attendre que le backend soit prêt
log "Attente du backend..."
for i in $(seq 1 30); do
    if curl -sf http://localhost:8000/api/health >/dev/null 2>&1; then
        ok "Backend prêt !"
        break
    fi
    sleep 2
    if [ "$i" -eq 30 ]; then
        err "Backend non disponible après 60s. Vérifiez: docker compose logs backend"
    fi
done

title "✅ Installation terminée !"
echo ""
echo -e "  ${GREEN}Interface web  :${NC} http://localhost"
echo -e "  ${GREEN}API directe    :${NC} http://localhost:8000/api"
echo -e "  ${GREEN}API docs       :${NC} http://localhost:8000/docs"
echo ""
echo -e "${YELLOW}Commandes utiles :${NC}"
echo "  docker compose logs -f        # Voir les logs"
echo "  docker compose down           # Arrêter"
echo "  ./build-rooms.sh web-vuln     # Rebuild une room"
echo ""

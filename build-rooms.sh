#!/bin/bash
# Script de build des images Docker pour les rooms
# Usage: ./build-rooms.sh [room_name]

set -e
cd "$(dirname "$0")"

RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
NC='\033[0m'

log() { echo -e "${BLUE}[*]${NC} $1"; }
ok()  { echo -e "${GREEN}[✓]${NC} $1"; }
warn(){ echo -e "${YELLOW}[!]${NC} $1"; }
err() { echo -e "${RED}[✗]${NC} $1"; exit 1; }

ROOMS=("web-vuln" "forensics" "ad-lab")
IMAGES=("mini-thm-web-vuln" "mini-thm-forensics" "mini-thm-ad-lab")

build_room() {
    local room=$1
    local image=$2
    log "Build de la room: $room → image: $image"
    if docker build -t "$image" "rooms/$room/"; then
        ok "Image $image construite avec succès"
    else
        err "Échec du build de $image"
    fi
}

if [ "$1" ]; then
    # Build une room spécifique
    for i in "${!ROOMS[@]}"; do
        if [ "${ROOMS[$i]}" = "$1" ]; then
            build_room "$1" "${IMAGES[$i]}"
            exit 0
        fi
    done
    err "Room inconnue: $1 (disponibles: ${ROOMS[*]})"
else
    # Build toutes les rooms
    log "Build de toutes les rooms..."
    for i in "${!ROOMS[@]}"; do
        build_room "${ROOMS[$i]}" "${IMAGES[$i]}"
    done
    ok "Toutes les images buildées !"
    echo ""
    log "Images disponibles:"
    docker images | grep "mini-thm"
fi

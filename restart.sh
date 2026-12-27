#!/bin/bash
# Back up the volumes, sync ./mods into the data volume and recreate the container.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Environment variables
# shellcheck disable=SC1091
source /etc/environment

# Mods are loaded from /data/mods; docker-compose.yml mounts
# /var/www/minecraft-server/volumes/data as /data.
MODS_TARGET_DIR="/var/www/minecraft-server/volumes/data/mods"

# Stop, back up and leave the server stopped while the mods are replaced
bash "$SCRIPT_DIR/backup.sh" --no-restart

# Update the mods
echo "Copying server mods"
shopt -s nullglob
MOD_FILES=("$SCRIPT_DIR"/mods/*.jar)
shopt -u nullglob
if [ "${#MOD_FILES[@]}" -gt 0 ]; then
    rm -rf "$MODS_TARGET_DIR"
    mkdir -p "$MODS_TARGET_DIR"
    cp -v "${MOD_FILES[@]}" "$MODS_TARGET_DIR/"
else
    echo "No .jar files in ./mods, keeping the current mods in $MODS_TARGET_DIR"
fi

# Build and run the application
sudo docker compose up --build --force-recreate --no-deps -d

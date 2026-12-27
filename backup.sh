#!/bin/bash
# Usage: backup.sh [--no-restart]
#   Stops the server, zips /var/www/minecraft-server/volumes into
#   /var/www/minecraft-server/backups/volumes-DDMMYYYY-HHMMSS.zip, deletes
#   backups older than 30 days and starts the server again.
#   --no-restart  leave the server stopped afterwards (used by install.sh)
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Environment variables
# shellcheck disable=SC1091
source /etc/environment

RESTART=true
if [ "${1:-}" = "--no-restart" ]; then
    RESTART=false
fi

VOLUMES_DIR="/var/www/minecraft-server/volumes"
BACKUP_DIR="/var/www/minecraft-server/backups"
TIMESTAMP=$(date +"%d%m%Y-%H%M%S")
BACKUP_FILE="$BACKUP_DIR/volumes-$TIMESTAMP.zip"

if [ ! -d "$VOLUMES_DIR" ]; then
    echo "Error: $VOLUMES_DIR does not exist, nothing to back up." >&2
    exit 1
fi

# Stop containers
sudo docker compose down

# Start the server again on exit, even if the backup failed
start_server() {
    if [ "$RESTART" = true ]; then
        cd "$SCRIPT_DIR"
        sudo docker compose up --build --force-recreate --no-deps -d
    fi
}
trap start_server EXIT

mkdir -p "$BACKUP_DIR"

echo "Creating backup of $VOLUMES_DIR at $BACKUP_FILE"
(cd "$VOLUMES_DIR" && zip -r "$BACKUP_FILE" .)

echo "Removing backups older than 30 days"
find "$BACKUP_DIR" -name "*.zip" -type f -mtime +30 -exec rm {} \;

echo "Backup completed successfully"

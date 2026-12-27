#!/bin/bash
# Usage: restoration.sh <backup-file.zip>
#   The file name is relative to /var/www/minecraft-server/backups (an absolute
#   path also works). The current volumes are moved aside, not deleted.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$SCRIPT_DIR"

# Environment variables
# shellcheck disable=SC1091
source /etc/environment

# Verify if the backup file is provided
if [ -z "${1:-}" ]; then
    echo "Usage: $0 <backup-file.zip>" >&2
    exit 1
fi

BACKUP_DIR="/var/www/minecraft-server/backups"
VOLUME_DIR="/var/www/minecraft-server/volumes"
if [[ "$1" = /* ]]; then
    BACKUP_FILE="$1"
else
    BACKUP_FILE="$BACKUP_DIR/$1"
fi

# Verify if the backup file exists and is a valid zip
if [ ! -f "$BACKUP_FILE" ]; then
    echo "Error: backup file $BACKUP_FILE does not exist." >&2
    exit 1
fi
if ! unzip -tq "$BACKUP_FILE" >/dev/null; then
    echo "Error: $BACKUP_FILE is not a valid zip archive." >&2
    exit 1
fi

# Stop containers before touching the data
sudo docker compose down

# Keep the current volumes instead of deleting them
if [ -d "$VOLUME_DIR" ]; then
    PREVIOUS_DIR="$VOLUME_DIR.pre-restore-$(date +"%d%m%Y-%H%M%S")"
    echo "Moving current volumes to $PREVIOUS_DIR"
    sudo mv "$VOLUME_DIR" "$PREVIOUS_DIR"
fi
mkdir -p "$VOLUME_DIR"

echo "Restoring backup from $BACKUP_FILE..."
sudo unzip -q "$BACKUP_FILE" -d "$VOLUME_DIR"

# Start containers
sudo docker compose up --build --force-recreate --no-deps -d
echo "Restore completed. Delete ${PREVIOUS_DIR:-the previous volumes} once the server works."

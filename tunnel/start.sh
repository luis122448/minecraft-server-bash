#!/bin/bash
set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_DIR"

# Environment variables
# shellcheck disable=SC1091
source /etc/environment

: "${SERVER_HOST:?SERVER_HOST is not set in /etc/environment}"
: "${SERVER_USER:?SERVER_USER is not set in /etc/environment}"
: "${SERVER_LOCAL_USER:?SERVER_LOCAL_USER is not set in /etc/environment}"
: "${MINECRAFT_SERVER_APP_PORT:?MINECRAFT_SERVER_APP_PORT is not set in /etc/environment}"
: "${MINECRAFT_SERVER_RCON_PORT:?MINECRAFT_SERVER_RCON_PORT is not set in /etc/environment}"

KEY_FILE="$REPO_DIR/ssh/key.pem"
if [ ! -f "$KEY_FILE" ]; then
    echo "Error: $KEY_FILE not found (see ssh/README.md)." >&2
    exit 1
fi

# Key permissions
chmod 600 "$KEY_FILE"

# Tunnel service
AUTOSSH="./tunnel/minecraft-tunnel.service"
rm -f "$AUTOSSH"

cat <<EOS > "$AUTOSSH"
[Unit]
Description=Túnel SSH persistente con autossh para el servidor de Minecraft
After=network.target

[Service]
User=${SERVER_LOCAL_USER}
ExecStart=/usr/bin/autossh -M 0 -o StrictHostKeyChecking=no -i ${KEY_FILE} -N -R ${MINECRAFT_SERVER_APP_PORT}:localhost:${MINECRAFT_SERVER_APP_PORT} -R ${MINECRAFT_SERVER_RCON_PORT}:localhost:${MINECRAFT_SERVER_RCON_PORT} ${SERVER_USER}@${SERVER_HOST}
Restart=always
RestartSec=10
Environment=AUTOSSH_GATETIME=0

[Install]
WantedBy=multi-user.target
EOS

echo "Copying minecraft-tunnel service"
sudo rm -f /etc/systemd/system/minecraft-tunnel.service
sudo cp "$AUTOSSH" /etc/systemd/system/minecraft-tunnel.service

echo "Starting minecraft-tunnel service"
sudo systemctl daemon-reload
sudo systemctl enable minecraft-tunnel.service
sudo systemctl restart minecraft-tunnel.service

# echo "minecraft-tunnel service status"
# sudo systemctl status minecraft-tunnel.service

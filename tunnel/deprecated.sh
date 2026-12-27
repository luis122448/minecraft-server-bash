#!/bin/bash
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")/.."

# Environment variables
# shellcheck disable=SC1091
source /etc/environment

echo "Starting tunnel..."
ssh -i ./ssh/key.pem -N -R 25565:localhost:25565 "${SERVER_USER}@${SERVER_HOST}"

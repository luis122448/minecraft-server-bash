#!/bin/bash
# Description: Stop the application
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

# Stop the application
sudo docker compose down

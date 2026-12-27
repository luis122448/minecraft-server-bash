#!/bin/bash
# Description: Deploy the application
set -euo pipefail

cd "$(dirname "${BASH_SOURCE[0]}")"

# Pull the latest changes (before stopping, so a failed pull leaves the server running)
sudo git pull origin main

# Stop the application
sudo docker compose down

# Build and run the application
sudo docker compose up --build --force-recreate --no-deps -d

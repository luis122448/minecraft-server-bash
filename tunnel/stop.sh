#!/bin/bash
set -euo pipefail

sudo systemctl stop minecraft-tunnel.service
sudo systemctl disable minecraft-tunnel.service

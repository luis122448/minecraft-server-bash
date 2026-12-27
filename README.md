![Project logo](./resources/logo.png)

# Minecraft Server Bash

Bash scripts to install, run, back up and expose a Vanilla or Forge Minecraft server in Docker.

![Bash](https://img.shields.io/badge/Bash-4EAA25?logo=gnubash&logoColor=white)
![Docker](https://img.shields.io/badge/Docker_Compose-2496ED?logo=docker&logoColor=white)
![Minecraft](https://img.shields.io/badge/Minecraft-Vanilla%20%7C%20Forge-62B47A?logo=minecraft&logoColor=white)
![itzg/minecraft-server](https://img.shields.io/badge/image-itzg%2Fminecraft--server-blue)
![autossh](https://img.shields.io/badge/autossh-reverse_tunnel-555555?logo=openssh&logoColor=white)
![systemd](https://img.shields.io/badge/systemd-service-30D475)

---

## Overview

This repository is a set of shell scripts around the [`itzg/minecraft-server`](https://github.com/itzg/docker-minecraft-server) Docker image. It:

- generates the `.env` file that configures the container (version, server type, game mode, RAM, RCON);
- prepares the host volume layout under `/var/www/minecraft-server`;
- copies your Forge mods and server icon into the data volume;
- starts, stops, redeploys, backs up and restores the server with Docker Compose;
- optionally publishes the server through a persistent reverse SSH tunnel (autossh + systemd) to a remote VM with a public IP, so a home machine can host the game without opening ports on the local router.

## Features

- **Interactive or flag-driven setup**: `install.sh` accepts flags or prompts for missing values. Re-running it keeps the existing world unless you confirm the reset or pass `--force`.
- **Vanilla or Forge**: `TYPE=VANILLA` or `TYPE=FORGE`; Forge mods are copied from `./mods`.
- **RCON enabled** for remote console access (for example with `mcrcon`).
- **Zip backups** of the whole volume directory, with automatic deletion of backups older than 30 days.
- **Restore** from a selected backup file; the current volumes are moved aside, not deleted.
- **Clean reset** of world data, with a confirmation prompt.
- **Reverse SSH tunnel** for the game and RCON ports, installed as the `minecraft-tunnel` systemd service.
- Performance defaults: Aikar JVM flags, log timestamps, timezone `America/Lima`.

## Architecture

```mermaid
flowchart LR
    P[Players] -->|"25565/tcp"| VM["Remote VM<br/>(public IP, sshd GatewayPorts)"]
    A[Admin / mcrcon] -->|"25575/tcp"| VM
    VM <-->|"reverse SSH tunnel<br/>autossh (minecraft-tunnel.service)"| H
    subgraph H[Host machine]
        S[Bash scripts] -->|generate| E[.env]
        E --> C["Docker Compose<br/>itzg/minecraft-server<br/>container: minecraft-server"]
        C <--> V["/var/www/minecraft-server/volumes/data"]
        S -->|zip| B["/var/www/minecraft-server/backups"]
    end
    L[LAN players] -->|"host-ip:25565"| C
```

## Requirements

On the host machine:

- Linux with `sudo`
- Docker and the Docker Compose plugin (`docker compose`)
- `git`, `zip`, `unzip`, `tree`
- `autossh` (only for the reverse tunnel)
- [`mcrcon`](https://github.com/Tiiffi/mcrcon) (optional, for the remote console)

On the remote VM (only for the tunnel): an SSH server reachable with a key pair, and the game/RCON ports open in its firewall.

### Install mcrcon (optional)

```bash
# Ubuntu / Debian
sudo apt-get update
sudo apt-get install gcc build-essential make git zip unzip tree

# Arch Linux
sudo pacman -S gcc make git zip unzip tree

# Build and install
cd /opt
sudo git clone https://github.com/Tiiffi/mcrcon.git
cd /opt/mcrcon
sudo make
sudo make install
mcrcon -h
```

## Quick start

The scripts use absolute paths, so the repository must be cloned to `/var/www/minecraft-server/configurations/minecraft-server-bash`.

```bash
# 1. Create the base directory and take ownership
sudo mkdir -p /var/www/minecraft-server/configurations
sudo chown -R $USER:$USER /var/www/minecraft-server

# 2. Clone the repository
cd /var/www/minecraft-server/configurations
git clone https://github.com/luis122448/minecraft-server-bash.git
cd minecraft-server-bash

# 3. (Forge only) put your mods in ./mods  - see mods/README.md
cp /path/to/your/mods/*.jar ./mods/

# 4. Generate the configuration and prepare the volumes
sudo bash ./install.sh -v <minecraft_version> -m <game_mode> -t <server_type> -r <ram> -p <rcon_password>
# example
sudo bash ./install.sh -v 1.20.1 -m survival -t forge -r 12G -p '<your-rcon-password>'

# 5. Start the server
bash deploy.sh
sudo docker ps            # container "minecraft-server" should be running
```

### `install.sh` options

| Flag | Meaning | Allowed values / example | Default |
|------|---------|--------------------------|---------|
| `-v` | Minecraft version | `1.20.1` | prompted |
| `-m` | Game mode | `survival`, `creative`, `adventure`, `spectator` | `survival` (prompt) |
| `-t` | Server type | `vanilla`, `forge` | `vanilla` (prompt) |
| `-r` | RAM for the JVM / container | `4G`, `12G` | `4G` |
| `-p` | RCON password | any string | none |
| `-f`, `--force` | Delete the existing world data (after a backup) without asking | | off |
| `-h` | Show help | | |

Missing options are asked interactively. If `/var/www/minecraft-server/volumes/data` already holds data, `install.sh`:

1. runs `backup.sh --no-restart` (stops the server and zips the volumes) and aborts if the backup fails;
2. asks whether to delete the existing world (default **No**). With `-f` / `--force` it deletes it without asking; without a terminal and without `--force` it keeps it;
3. regenerates `.env` and, for Forge, replaces `volumes/data/mods` with `./mods/*.jar`.

The server is left stopped; start it with `bash deploy.sh`.

Mods must match the Minecraft/Forge version. A Forge installer JAR can optionally be placed at `./server/forge-installer.jar` (`server/start.sh` runs it with the configured memory); the `itzg/minecraft-server` image can also install Forge on its own from `VERSION`.

### Connecting

| From | Address |
|------|---------|
| Same machine | `localhost:25565` |
| Local network | `<host-lan-ip>:25565` (find it with `hostname -I`) |
| Internet (with tunnel) | `<remote-vm-public-ip>:25565` |
| RCON console | `mcrcon -H <host> -P 25575 -p <rcon_password>` |

## Exposing the server with a reverse SSH tunnel

1. On the remote VM, allow forwarded ports to bind publicly in `/etc/ssh/sshd_config` and restart `sshd`:

   ```
   AllowTcpForwarding yes
   GatewayPorts yes
   ```

2. Open `MINECRAFT_SERVER_APP_PORT` and `MINECRAFT_SERVER_RCON_PORT` (25565 and 25575 by default) in the VM firewall / security group.
3. Copy the private key to `./ssh/key.pem` (git-ignored; see `ssh/README.md`).
4. Define the tunnel variables in `/etc/environment` on the host (see [Configuration](#configuration)).
5. Install and start the service:

   ```bash
   bash ./tunnel/start.sh    # writes, enables and starts minecraft-tunnel.service
   bash ./tunnel/stop.sh     # stops and disables it
   ```

## Configuration

### Host variables (`/etc/environment`)

Sourced by the scripts; used by the tunnel.

| Variable | Purpose |
|----------|---------|
| `SERVER_HOST` | Public host/IP of the remote VM |
| `SERVER_USER` | SSH user on the remote VM |
| `SERVER_LOCAL_USER` | Local user that runs the `minecraft-tunnel` service |
| `MINECRAFT_SERVER_APP_PORT` | Game port forwarded by the tunnel (25565) |
| `MINECRAFT_SERVER_RCON_PORT` | RCON port forwarded by the tunnel (25575) |

### Container variables (`.env`, generated by `install.sh`)

| Variable | Value set by the script |
|----------|-------------------------|
| `EULA` | `true` |
| `SERVER_NAME`, `SERVER_PORT` | server name, `25565` |
| `VERSION` | `-v` |
| `MINECRAFT_SERVER_APP_PORT`, `MINECRAFT_SERVER_RCON_PORT` | `25565`, `25575` (host port mapping in `docker-compose.yml`) |
| `TYPE` | `FORGE` or `VANILLA` (`-t`) |
| `CF_SERVER_MOD`, `CF_BASE_DIR` | Forge only |
| `ENABLE_RCON`, `RCON_PASSWORD` | `true`, `-p` |
| `MEMORY`, `INIT_MEMORY`, `MAX_MEMORY` | `-r` |
| `TZ` | `America/Lima` |
| `MODE` | `-m` |
| `DIFFICULTY`, `ALLOW_CHEATS`, `MAX_PLAYERS`, `ONLINE_MODE`, `ALLOW_FLIGHT`, `ICON` | `hard`, `true`, `20`, `false`, `true`, `/data/icon.png` |
| `USE_AIKAR_FLAGS`, `LOG_TIMESTAMP` | `true`, `true` |

To change fixed values (difficulty, max players, online mode, server name), edit them in `.env` after running `install.sh` and redeploy. `.env`, keys and JARs are git-ignored; never commit them.

### Files and paths

| Path | Purpose |
|------|---------|
| `/var/www/minecraft-server/volumes/data` | Container `/data` volume (world, configs, mods) |
| `/var/www/minecraft-server/backups` | Zip backups |
| `resources/icon.png` | Server icon copied to `/data/icon.png` |
| `scripts/gamerules.sh` | Example RCON gamerule commands (`naturalRegeneration false`, `playersSleepingPercentage 30`), run manually |

## Operations

| Task | Command | Notes |
|------|---------|-------|
| Deploy / update | `bash deploy.sh` | `git pull origin main`, `docker compose down`, `docker compose up -d --force-recreate` |
| Stop | `bash stop.sh` | `docker compose down` |
| Backup | `bash backup.sh` | Stops the server, zips `volumes/` to `backups/volumes-DDMMYYYY-HHMMSS.zip`, deletes backups older than 30 days, starts again (also if the backup fails). `--no-restart` leaves it stopped |
| Restore | `bash restoration.sh volumes-DDMMYYYY-HHMMSS.zip` | File name relative to `/var/www/minecraft-server/backups` (or an absolute path); checks the zip, stops the server, moves `volumes/` to `volumes.pre-restore-<timestamp>`, extracts the backup and restarts |
| Update mods / restart | `bash restart.sh` | Backs up, replaces `volumes/data/mods` with `./mods/*.jar` (kept as is if `./mods` has no JARs), recreates the container |
| Reset world | `bash clean.sh` | Asks for confirmation, stops the server and deletes `volumes/data` |

Backups stop the server for their duration. The scripts change to their own directory first, so they can be called from any working directory. After a successful restore, delete the `volumes.pre-restore-*` directory to free the space.

## Project structure

```
minecraft-server-bash/
├── install.sh            # generate .env, prepare volumes, copy mods and icon
├── docker-compose.yml    # itzg/minecraft-server service "minecraft-server"
├── deploy.sh             # pull and (re)start
├── stop.sh               # stop
├── restart.sh            # backup + mods update + restart
├── backup.sh             # zip backup with 30-day retention
├── restoration.sh        # restore a backup
├── clean.sh              # delete world data
├── mods/                 # Forge mod JARs (git-ignored) + README
├── server/start.sh       # optional Forge installer runner
├── scripts/gamerules.sh  # sample RCON gamerules
├── ssh/                  # key.pem for the tunnel (git-ignored) + README
├── tunnel/
│   ├── start.sh          # create and start minecraft-tunnel.service (autossh)
│   ├── stop.sh           # stop and disable the service
│   └── deprecated.sh     # old plain-ssh tunnel
└── resources/            # logo.png, icon.png
```

## Troubleshooting

- **Server crashes on start with Forge**: check that every mod in `./mods` matches the Minecraft and Forge versions (`sudo docker logs minecraft-server`).
- **Not reachable from the internet**: verify `GatewayPorts yes` on the VM, the VM firewall rules, and `sudo systemctl status minecraft-tunnel`.
- **Permission errors on volumes**: re-run `sudo chown -R $USER:$USER /var/www/minecraft-server`.
- **Scripts fail with path errors**: the repository must live in `/var/www/minecraft-server/configurations/minecraft-server-bash`.
- **Mods not loaded after an update**: mods are read from `/data/mods`, which is `/var/www/minecraft-server/volumes/data/mods` on the host; run `bash restart.sh` to copy `./mods/*.jar` there.
- **`install.sh` aborts with "backup.sh failed"**: the existing data could not be backed up (check `zip` and free disk space); nothing was modified.

## Related repositories

- [minecraft-docker](https://github.com/luis122448/minecraft-docker): the predecessor (October 2024). It keeps the data in `./data` inside the repository, with a fixed CurseForge-style `.env`, and has no restore script or SSH tunnel. This repository replaced it from late October 2024.

## Author

**Luis Antonio Calvo Quispe**

- Portal: [bbg.pe](https://bbg.pe)
- GitHub: [@luis122448](https://github.com/luis122448)

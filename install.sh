#!/bin/bash
set -euo pipefail

# Relative paths (./server, ./mods, ./resources, .env) are resolved from the repository
cd "$(dirname "${BASH_SOURCE[0]}")"

# --- Configuration Variables ---
SCRIPT_NAME=$(basename "$0")
MC_VERSION="" # Minecraft version
MC_MODE=""    # Game mode (survival, creative, adventure, spectator)
MC_TYPE=""    # Server type (vanilla, forge)
ENV_FILE=".env"
ENV_FILE_BAK=".env.bak"
RAM_SERVER="4G" # Default RAM allocation
SERVER_DIR="/var/www/minecraft-server" # Base server directory
RCON_PASSWORD="" # RCON password (should be set in environment)
FORCE=false     # Delete existing world data without asking (-f / --force)

# --- Functions ---

# Displays script usage
show_usage() {
    echo "Usage: $SCRIPT_NAME [OPTIONS]"
    echo ""
    echo "Initializes or updates the Minecraft server configuration."
    echo ""
    echo "Options:"
    echo "  -v <version>  Specify the Minecraft version (e.g., 1.20.1)"
    echo "  -m <mode>     Specify the game mode (survival, creative, adventure, spectator)"
    echo "  -t <type>     Specify the server type (vanilla, forge)"
    echo "  -r <ram>      Specify the RAM allocation for the server (default: ${RAM_SERVER})"
    echo "  -p <password> Specify the RCON password"
    echo "  -f, --force   Delete the existing world data (after a backup) without asking"
    echo "  -h            Show this help message"
    echo ""
    echo "If options are not provided, the script will prompt for them."
    echo "Existing world data is kept unless you confirm the reset or pass --force."
}

# Prompts for input with validation
prompt_input() {
    local prompt_text="$1"
    local var_name="$2"
    local allowed_values="$3" # Space-separated string of allowed values
    local default_value="$4"

    local input_value=""
    while true; do
        if [ -n "$default_value" ]; then
            read -r -p "$prompt_text [$default_value]: " input_value
        else
            read -r -p "$prompt_text: " input_value
        fi

        # Use default if input is empty and default exists
        if [ -z "$input_value" ] && [ -n "$default_value" ]; then
            input_value="$default_value"
            echo "Using default: $input_value"
        fi

        # Basic validation
        if [ -z "$input_value" ]; then
            echo "Error: This value is required."
        elif [ -n "$allowed_values" ]; then
            # Convert input to lowercase for case-insensitive comparison
            local lower_input lower_val
            lower_input=$(echo "$input_value" | tr '[:upper:]' '[:lower:]')
            local found=false
            for val in $allowed_values; do
                lower_val=$(echo "$val" | tr '[:upper:]' '[:lower:]')
                if [ "$lower_input" == "$lower_val" ]; then
                    input_value="$lower_input" # Store the validated lowercase value
                    found=true
                    break
                fi
            done
            if [ "$found" = true ]; then
                break # Valid input
            else
                echo "Error: Invalid value '$input_value'. Allowed values are: $allowed_values"
            fi
        else
            # No specific allowed values, any non-empty is okay
            break
        fi
    done
    # Assign the validated value back to the variable passed by name
    printf -v "$var_name" '%s' "$input_value"
}

# --- Main Script Logic ---

# Environment variables
# Consider if sourcing /etc/environment is truly needed or if specific vars should be checked/prompted
source /etc/environment || echo "Warning: Could not source /etc/environment"

# --- Argument Parsing ---
# Translate the long option --force into -f for getopts
ARGS=()
for arg in "$@"; do
    if [ "$arg" = "--force" ]; then
        ARGS+=("-f")
    else
        ARGS+=("$arg")
    fi
done
set -- "${ARGS[@]+"${ARGS[@]}"}"

while getopts ":v:m:t:hr:p:f" opt; do
    case $opt in
        v)
            MC_VERSION="$OPTARG"
            ;;
        m)
            MC_MODE="$OPTARG"
            ;;
        t)
            MC_TYPE="$OPTARG"
            ;;
        r)
            RAM_SERVER="$OPTARG"
            ;;
        p)
            RCON_PASSWORD="$OPTARG"
            ;;
        f)
            FORCE=true
            ;;
        h)
            show_usage
            exit 0
            ;;
        :)
            echo "Error: Option -$OPTARG requires an argument." >&2
            show_usage
            exit 1
            ;;
        \?)
            echo "Error: Invalid option -$OPTARG" >&2
            show_usage
            exit 1
            ;;
    esac
done

# Shift off the options and their arguments
shift $((OPTIND-1))

# --- Interactive Prompts (if arguments not provided) ---

echo "--- Minecraft Server Setup ---"

# Prompt for Version
if [ -z "$MC_VERSION" ]; then
    prompt_input "Enter Minecraft version (e.g., 1.20.1)" MC_VERSION "" ""
    if [ -z "$MC_VERSION" ]; then
         echo "Error: Minecraft version is required."
         exit 1
    fi
fi

# Prompt for Mode
if [ -z "$MC_MODE" ]; then
    prompt_input "Enter game mode (survival, creative, adventure, spectator)" MC_MODE "survival creative adventure spectator" "survival"
fi

# Prompt for Type
if [ -z "$MC_TYPE" ]; then
    prompt_input "Enter server type (vanilla or forge)" MC_TYPE "vanilla forge" "vanilla"
fi

# Prompt for RAM
if [ -z "$RAM_SERVER" ]; then
    prompt_input "Enter RAM allocation for server (e.g., 2G, 4G)" RAM_SERVER "" "4G"
fi

# Normalize and validate values given as flags
MC_MODE=$(echo "$MC_MODE" | tr '[:upper:]' '[:lower:]')
MC_TYPE=$(echo "$MC_TYPE" | tr '[:upper:]' '[:lower:]')
case "$MC_MODE" in
    survival|creative|adventure|spectator) ;;
    *) echo "Error: Invalid game mode '$MC_MODE'. Allowed values are: survival creative adventure spectator" >&2; exit 1 ;;
esac
case "$MC_TYPE" in
    vanilla|forge) ;;
    *) echo "Error: Invalid server type '$MC_TYPE'. Allowed values are: vanilla forge" >&2; exit 1 ;;
esac

echo ""
echo "--- Configuration Summary ---"
echo "Version: $MC_VERSION"
echo "Mode:    $MC_MODE"
echo "Type:    $MC_TYPE"
echo "Ram:     $RAM_SERVER"
echo "---------------------------"
echo ""

# --- Pre-setup Checks and Directory Management ---

# Change owner of the directory
# Note: Running this with sudo might require password. Ensure script is run as root or with appropriate sudoers config.
# echo "Setting ownership for $SERVER_DIR..."
# sudo chown -R "$USER":"$USER" "$SERVER_DIR" || { echo "Error: Failed to set ownership. Check permissions or run with sudo."; exit 1; }
# echo "Ownership set."

# Create directories if not exists
echo "Ensuring necessary directories exist..."
if [ ! -d "$SERVER_DIR/volumes" ]; then
    echo "Creating $SERVER_DIR/volumes..."
    sudo mkdir -p "$SERVER_DIR/volumes" || { echo "Error: Failed to create volumes directory."; exit 1; }
fi

if [ ! -d "$SERVER_DIR/backups" ]; then
    echo "Creating $SERVER_DIR/backups..."
    sudo mkdir -p "$SERVER_DIR/backups" || { echo "Error: Failed to create backups directory."; exit 1; }
fi
echo "Directories checked."

# --- .env File Generation ---

echo "Generating .env file..."

# Backup environment file and create a new one
# Using printf to build the content string allows for easier conditional sections
ENV_CONTENT="# Important: This file is used by docker-compose.yml\n"
ENV_CONTENT+="EULA=true\n" # Assuming EULA is always accepted
ENV_CONTENT+="SERVER_NAME=\"La Mantita Server\"\n"
ENV_CONTENT+="SERVER_PORT=25565\n" # Default server port
ENV_CONTENT+="VERSION=${MC_VERSION}\n"
ENV_CONTENT+="\n"
ENV_CONTENT+="# Port Configuration\n"
ENV_CONTENT+="MINECRAFT_SERVER_APP_PORT=25565\n"
ENV_CONTENT+="MINECRAFT_SERVER_RCON_PORT=25575\n"
ENV_CONTENT+="\n"

# Add type-specific configuration
if [ "$MC_TYPE" == "forge" ]; then
    ENV_CONTENT+="# Server Type: Forge (or Modded based on image)\n"
    ENV_CONTENT+="TYPE=FORGE\n" # Changed from CURSEFORGE, depends on image
    # These paths are highly image-dependent. Keep them if they match your Docker image.
    ENV_CONTENT+="CF_SERVER_MOD=/data/mods/server.zip\n"
    ENV_CONTENT+="CF_BASE_DIR=/data\n"
    ENV_CONTENT+="\n"
elif [ "$MC_TYPE" == "vanilla" ]; then
    ENV_CONTENT+="# Server Type: Vanilla\n"
    ENV_CONTENT+="TYPE=VANILLA\n"
    ENV_CONTENT+="\n"
fi

ENV_CONTENT+="# RCON Configuration\n"
ENV_CONTENT+="ENABLE_RCON=true\n"
ENV_CONTENT+="RCON_PASSWORD=${RCON_PASSWORD}\n"
ENV_CONTENT+="\n"
ENV_CONTENT+="# Memory Allocation\n"
ENV_CONTENT+="MEMORY=${RAM_SERVER}\n"      # Total memory for container
ENV_CONTENT+="INIT_MEMORY=${RAM_SERVER}\n" # Initial Java heap size
ENV_CONTENT+="MAX_MEMORY=${RAM_SERVER}\n"  # Maximum Java heap size
ENV_CONTENT+="\n"
ENV_CONTENT+="TZ=America/Lima\n" # Timezone
ENV_CONTENT+="\n"
ENV_CONTENT+="# Server Properties (server.properties)\n"
ENV_CONTENT+="MODE=${MC_MODE}\n" # Use the chosen mode
ENV_CONTENT+="DIFFICULTY=hard\n"
ENV_CONTENT+="ALLOW_CHEATS=true\n" # Assuming cheats allowed for setup/admin
ENV_CONTENT+="MAX_PLAYERS=20\n"
ENV_CONTENT+="ONLINE_MODE=false\n" # Be cautious with false unless intended for offline mode/LAN
ENV_CONTENT+="ICON=/data/icon.png\n" # Path inside the container volume
ENV_CONTENT+="ALLOW_FLIGHT=true\n"
ENV_CONTENT+="\n"
ENV_CONTENT+="# Advanced Settings\n"
ENV_CONTENT+="USE_AIKAR_FLAGS=true\n" # Recommended for performance on recent Java
ENV_CONTENT+="LOG_TIMESTAMP=true\n"

# Create backup and write the new .env file
cp -f "$ENV_FILE" "$ENV_FILE_BAK" 2>/dev/null || echo "No existing $ENV_FILE to backup."
printf "%b" "$ENV_CONTENT" > "$ENV_FILE" || { echo "Error: Failed to write $ENV_FILE."; exit 1; }
echo ".env file generated."

# --- Update server/start.sh ---
echo "Updating memory allocation in server/start.sh..."
if [ -f "./server/start.sh" ]; then
    # Use sed to replace the MEMORY variable, handling potential quotes
    sed -i "s/^MEMORY=.*$/MEMORY=\"${RAM_SERVER}\"/" "./server/start.sh" || { echo "Error: Failed to update server/start.sh."; exit 1; }
    echo "server/start.sh updated with MEMORY=${RAM_SERVER}."
else
    echo "Warning: ./server/start.sh not found. Skipping update."
fi

# --- Server Data Management ---

DATA_DIR="$SERVER_DIR/volumes/data"

# Existing world data is never deleted unless the user confirms or passes --force,
# and it is always backed up before this script modifies it.
if [ -d "$DATA_DIR" ] && [ -n "$(ls -A "$DATA_DIR" 2>/dev/null)" ]; then
    WIPE_DATA=false
    if [ "$FORCE" = true ]; then
        WIPE_DATA=true
    elif [ -t 0 ]; then
        read -r -p "Existing world data found in $DATA_DIR. Delete it and start a fresh world? A backup is made first. (y/N): " confirm_delete || confirm_delete=""
        if [[ "$confirm_delete" =~ ^[Yy]$ ]]; then
            WIPE_DATA=true
        fi
    fi

    # Backup server data and leave the server stopped while it is modified
    echo "Running backup script..."
    bash ./backup.sh --no-restart || { echo "Error: backup.sh failed. Aborting so no data is modified without a backup." >&2; exit 1; }
    echo "Backup finished."

    if [ "$WIPE_DATA" = true ]; then
        echo "Removing current server data ($DATA_DIR)..."
        rm -rf "$DATA_DIR" || { echo "Error: Failed to remove server data." >&2; exit 1; }
        echo "Server data removed. A new world will be generated on the next start."
    else
        echo "Keeping the existing world data in $DATA_DIR (use --force to reset it)."
    fi
else
    echo "No existing world data in $DATA_DIR. Skipping backup."
fi

# Initialize server data - This part seems specific to a particular Docker image/setup
# It zips a local 'server' directory and copies it to the volumes. This is unusual.
# Ensure this matches how your Docker image expects initial data or a modpack.
echo "Initialize server data (based on local ./server directory)..."
if [ -d "./server" ]; then
    echo "Zipping ./server directory..."
    zip -r ./server/server.zip ./server || { echo "Error: Failed to zip ./server directory."; exit 1; }

    echo "Creating data/mods directory in volumes..."
    mkdir -p "$SERVER_DIR/volumes/data/mods" || { echo "Error: Failed to create data/mods directory in volumes."; exit 1; }

    echo "Copying server.zip to volumes/data/mods..."
    cp -rv ./server/server.zip "$SERVER_DIR/volumes/data/mods/server.zip" || { echo "Error: Failed to copy server.zip."; exit 1; }

    echo "Removing temporary server.zip..."
    rm -rf ./server/server.zip || echo "Warning: Failed to remove temporary server.zip."
    echo "Server data initialization complete."
else
    echo "Warning: Local ./server directory not found. Skipping server data initialization."
fi


# Copy server mods - This is only relevant for Forge/Modded servers
if [ "$MC_TYPE" == "forge" ]; then
    echo "Copying server mods (for Forge)..."
    if [ -d "./mods" ]; then
        # This path '/var/www/minecraft-server/volumes/data/server/nogui/mods' is specific.
        # Ensure this matches where your Forge Docker image expects mods.
        MODS_TARGET_DIR="$SERVER_DIR/volumes/data/mods"
        echo "Target mods directory: $MODS_TARGET_DIR"

        # Clear existing mods if directory exists
        if [ -d "$MODS_TARGET_DIR" ]; then
          echo "Clearing existing mods in $MODS_TARGET_DIR..."
          rm -rf "$MODS_TARGET_DIR" || echo "Warning: Failed to remove existing mods."
        fi

        echo "Creating $MODS_TARGET_DIR..."
        mkdir -p "$MODS_TARGET_DIR" || { echo "Error: Failed to create mods target directory."; exit 1; }

        echo "Copying ./mods/*.jar to $MODS_TARGET_DIR..."
        cp -rv ./mods/*.jar "$MODS_TARGET_DIR/" || echo "Warning: Failed to copy mods. Ensure ./mods contains mod files/directories."
        echo "Mod copying complete."
    else
        echo "Warning: Local ./mods directory not found. Skipping mod copying."
    fi
else
    echo "Server type is Vanilla. Skipping mod copying."
fi

# Copy server icon
echo "Copying server icon..."
if [ -f "./resources/icon.png" ]; then
    ICON_TARGET_DIR="$SERVER_DIR/volumes/data"
    echo "Target icon directory: $ICON_TARGET_DIR"
    mkdir -p "$ICON_TARGET_DIR" # Ensure target directory exists
    cp -rv ./resources/icon.png "$ICON_TARGET_DIR/icon.png" || echo "Warning: Failed to copy server icon."
    echo "Server icon copied."
else
    echo "Warning: Local ./resources/icon.png not found. Skipping icon copying."
fi

echo ""
echo "Minecraft server initial configuration complete."
echo "Start the server with: bash deploy.sh"
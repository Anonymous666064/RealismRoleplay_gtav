#!/bin/bash
# =============================================================================
# PlayGTA5 - Extract all archives and prepare the game directory
# Run from: /mnt/shared/removable/Game_drive/Grand Theft Auto 5 Web Browser Game
# =============================================================================

set -o pipefail

BASE_DIR="$(pwd)"
GREEN='\033[0;32m'; YELLOW='\033[1;33m'; RED='\033[0;31m'; NC='\033[0m'

log()  { echo -e "${GREEN}[setup]${NC} $*"; }
warn() { echo -e "${YELLOW}[setup]${NC} $*"; }
err()  { echo -e "${RED}[setup]${NC} $*"; }

log "Working directory: $BASE_DIR"

# -----------------------------------------------------------------------------
# 1. Verify all required archives are present
# -----------------------------------------------------------------------------
log "Checking for game archives..."

missing=0
for i in 01 02 03 04 05 06 07 08 09 10 11 12 13 14; do
    f="playgta5-part-$i-of-14.zip"
    if [ ! -f "$BASE_DIR/$f" ]; then
        err "Missing: $f"
        missing=1
    fi
done

if [ ! -f "$BASE_DIR/playgta5-main.zip" ]; then
    err "Missing: playgta5-main.zip"
    missing=1
fi

if [ $missing -eq 1 ]; then
    err "Cannot continue without all archives."
    exit 1
fi

log "  All 15 archives present."

# -----------------------------------------------------------------------------
# 2. Install dependencies
# -----------------------------------------------------------------------------
log "Installing system packages (unzip, pv, python3, pip)..."
sudo apt-get update -qq
sudo apt-get install -y unzip pv python3 python3-pip

log "Installing Python packages..."
sudo pip3 install --break-system-packages flask requests psutil 2>/dev/null \
    || pip3 install --user flask requests psutil

# -----------------------------------------------------------------------------
# 3. Extract playgta5-main.zip first (contains serve_local.py and helpers)
# -----------------------------------------------------------------------------
log "Extracting playgta5-main.zip..."
unzip -q -o "$BASE_DIR/playgta5-main.zip" -d "$BASE_DIR"

# GitHub zips wrap content in a folder named after the repo
if [ -d "$BASE_DIR/playgta5-main" ]; then
    log "  Flattening playgta5-main/ ..."
    cp -a "$BASE_DIR/playgta5-main/." "$BASE_DIR/"
    rm -rf "$BASE_DIR/playgta5-main"
fi

# -----------------------------------------------------------------------------
# 4. Extract the 14 game data parts into mirror/
# -----------------------------------------------------------------------------
log "Extracting 14 game data parts into mirror/ ..."
mkdir -p "$BASE_DIR/mirror"

for i in 01 02 03 04 05 06 07 08 09 10 11 12 13 14; do
    zip="$BASE_DIR/playgta5-part-$i-of-14.zip"
    if [ ! -f "$zip" ]; then
        warn "  skipping part $i (missing)"
        continue
    fi

    # Count entries for the progress bar
    count=$(unzip -l "$zip" | tail -n1 | awk '{print $2}')
    [ -z "$count" ] && count=1

    printf "  [%s/14] %s " "$i" "$(basename "$zip")"
    unzip -o "$zip" -d "$BASE_DIR/mirror/" 2>/dev/null \
        | pv -l -s "$count" -N "files" > /dev/null
done

# -----------------------------------------------------------------------------
# 5. Extract any bonus installer archives, if present
# -----------------------------------------------------------------------------
for extra in "PlayGTA5-Installer-v2.zip" "PlayGTA5-Installer.zip"; do
    if [ -f "$BASE_DIR/$extra" ]; then
        log "Extracting $extra ..."
        unzip -q -o "$BASE_DIR/$extra" -d "$BASE_DIR"
    fi
done

# -----------------------------------------------------------------------------
# 6. Organize: pull runtime/ and top-level scripts out of mirror/
# -----------------------------------------------------------------------------
log "Organizing extracted files..."

# 6a. runtime/ -> project root
if [ ! -d "$BASE_DIR/runtime" ]; then
    rt=$(find "$BASE_DIR/mirror" -maxdepth 4 -type d -name runtime 2>/dev/null | head -1)
    if [ -n "$rt" ]; then
        log "  runtime/  <-  $(realpath --relative-to="$BASE_DIR" "$rt")"
        mv "$rt" "$BASE_DIR/runtime"
    fi
fi

# 6b. Core scripts -> project root
find "$BASE_DIR/mirror" -maxdepth 4 -type f \
     \( -name "serve_local.py" \
        -o -name "*.cmd" \
        -o -name "*.ps1" \
        -o -name "file-inventory.json" \
        -o -name "download-manifest.json" \) \
     -exec sh -c 'mv -n "$1" "$2/" 2>/dev/null || true' _ {} "$BASE_DIR" \;

# 6c. Second-pass: if playgta5-part-*/ folders still hold files, lift them up
for d in "$BASE_DIR"/mirror/playgta5-part-*/; do
    [ ! -d "$d" ] && continue
    find "$d" -maxdepth 1 -type f \
         \( -name "*.py" -o -name "*.sh" -o -name "*.md" -o -name "*.json" \) \
         -exec sh -c 'mv -n "$1" "$2/" 2>/dev/null || true' _ {} "$BASE_DIR" \;
done

# -----------------------------------------------------------------------------
# 7. Verify final layout
# -----------------------------------------------------------------------------
log "Verifying layout..."

if [ ! -f "$BASE_DIR/serve_local.py" ]; then
    err "serve_local.py is not at the project root."
    echo "Found in:"
    find "$BASE_DIR" -maxdepth 5 -name "serve_local.py" 2>/dev/null
    exit 1
fi
log "  serve_local.py       OK"

if [ -d "$BASE_DIR/runtime" ]; then
    log "  runtime/             OK"
else
    warn "  runtime/ not found (may be fine if the launcher creates it)"
fi

# serve_local.py accepts both mirror/GTA5 and mirror/mirror/GTA5
found_root=""
if [ -f "$BASE_DIR/mirror/GTA5/index.html" ]; then
    found_root="mirror/GTA5"
elif [ -f "$BASE_DIR/mirror/mirror/GTA5/index.html" ]; then
    found_root="mirror/mirror/GTA5"
fi

if [ -n "$found_root" ]; then
    log "  mirror root          OK  ($found_root)"
else
    warn "index.html not found in the usual spots."
    echo "Search results:"
    find "$BASE_DIR/mirror" -maxdepth 6 -name "index.html" 2>/dev/null | head -5
    warn "You may still be fine; serve_local.py will report any problem."
fi

# -----------------------------------------------------------------------------
# 8. Summary
# -----------------------------------------------------------------------------
echo
log "========================================="
log "Setup complete."
log "========================================="
echo
echo "Start the server with:"
echo "    python3 serve_local.py --verbose"
echo
echo "Then open:"
echo "    https://localhost:8000/"
echo
echo "Or, from another device on the same network, use the LAN URL"
echo "that serve_local.py prints on startup."
echo

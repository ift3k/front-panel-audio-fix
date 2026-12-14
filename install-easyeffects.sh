#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "[1/4] Checking EasyEffects and LSP LV2 plugins..."
MISSING_PKGS=()
if ! command -v easyeffects >/dev/null 2>&1; then
  MISSING_PKGS+=(easyeffects)
fi
if ! dpkg -s lsp-plugins-lv2 >/dev/null 2>&1 && ! dpkg -s lsp-plugins >/dev/null 2>&1; then
  MISSING_PKGS+=(lsp-plugins-lv2)
fi

if [[ ${#MISSING_PKGS[@]} -gt 0 ]]; then
  if command -v apt-get >/dev/null 2>&1; then
    echo "Installing missing Debian/Ubuntu packages: ${MISSING_PKGS[*]}"
    sudo apt-get update
    sudo apt-get install -y "${MISSING_PKGS[@]}"
  else
    echo "Error: apt-get not found. Please install manually: ${MISSING_PKGS[*]}" >&2
    exit 1
  fi
fi

echo "[2/4] Installing EasyEffects presets (Headphone-Bass-Clean + Pro-Voice-HD)..."
# EasyEffects 8+ uses ~/.local/share/easyeffects; EasyEffects 7.x uses ~/.config/easyeffects
for BASE_DIR in "${HOME}/.local/share/easyeffects" "${HOME}/.config/easyeffects"; do
  mkdir -p "${BASE_DIR}/output" "${BASE_DIR}/input"
  cp "${SCRIPT_DIR}/easyeffects/output/Headphone-Bass-Clean.json" "${BASE_DIR}/output/"
  cp "${SCRIPT_DIR}/easyeffects/input/Pro-Voice-HD.json" "${BASE_DIR}/input/"
done

echo "[3/4] Configuring login autostart..."
SERVICE_FLAGS="--gapplication-service"
if easyeffects --help 2>&1 | grep -q -- "--service-mode"; then
  SERVICE_FLAGS="--service-mode -w"
fi

mkdir -p "${HOME}/.config/autostart"
sed "s|^Exec=.*|Exec=/usr/bin/easyeffects ${SERVICE_FLAGS}|" \
  "${SCRIPT_DIR}/autostart/easyeffects-service.desktop" \
  > "${HOME}/.config/autostart/easyeffects-service.desktop"

echo "[4/4] Starting EasyEffects service and loading presets..."
if ! pgrep -x easyeffects >/dev/null 2>&1; then
  # shellcheck disable=SC2086
  nohup easyeffects ${SERVICE_FLAGS} >/dev/null 2>&1 &
  sleep 2
fi

easyeffects -l Headphone-Bass-Clean || true
easyeffects -l Pro-Voice-HD || true

echo "EasyEffects setup complete! Active presets:"
easyeffects -s || true

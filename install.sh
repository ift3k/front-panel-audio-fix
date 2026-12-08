#!/usr/bin/env bash
set -euo pipefail

ACP_SRC="/usr/share/alsa-card-profile/mixer/paths"
ACP_DST="${HOME}/.config/alsa-card-profile/paths"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ ! -d "${ACP_SRC}" ]]; then
  echo "Error: ${ACP_SRC} not found. Is alsa-card-profile / PipeWire installed?" >&2
  exit 1
fi

echo "[1/4] Copying ALSA card profile paths to ${ACP_DST}..."
mkdir -p "$(dirname "${ACP_DST}")"
rm -rf "${ACP_DST}"
cp -r "${ACP_SRC}" "${ACP_DST}"

echo "[2/4] Patching Front Headphone and Front Mic jack detection..."
python3 - "${ACP_DST}/analog-output-headphones.conf" "[Jack Front Headphone]" \
          "${ACP_DST}/analog-input-front-mic.conf" "[Jack Front Mic]" <<'EOF'
import sys

def patch_section(path: str, section: str) -> None:
    with open(path, "r", encoding="utf-8") as f:
        lines = f.readlines()

    out = []
    in_section = False
    has_unplugged = False
    inserted = False

    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            if in_section and not has_unplugged and not inserted:
                out.append("state.unplugged = unknown\n")
                inserted = True
            in_section = (stripped == section)
            has_unplugged = False
        elif in_section and stripped.startswith("state.unplugged"):
            has_unplugged = True
            line = "state.unplugged = unknown\n"
        out.append(line)

    if in_section and not has_unplugged and not inserted:
        out.append("state.unplugged = unknown\n")

    with open(path, "w", encoding="utf-8") as f:
        f.writelines(out)

args = sys.argv[1:]
for i in range(0, len(args), 2):
    patch_section(args[i], args[i + 1])
EOF

echo "[3/4] Installing systemd user overrides..."
mkdir -p "${HOME}/.config/systemd/user/wireplumber.service.d" \
         "${HOME}/.config/systemd/user/pipewire.service.d"
cp "${SCRIPT_DIR}/systemd/wireplumber.service.d/override.conf" \
   "${HOME}/.config/systemd/user/wireplumber.service.d/override.conf"
cp "${SCRIPT_DIR}/systemd/pipewire.service.d/override.conf" \
   "${HOME}/.config/systemd/user/pipewire.service.d/override.conf"

echo "[4/4] Reloading systemd user daemon and restarting PipeWire / WirePlumber..."
systemctl --user daemon-reload
systemctl --user restart pipewire pipewire-pulse wireplumber

echo "Done! You can now select Headphones and Front Microphone in Sound Settings."

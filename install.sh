#!/usr/bin/env bash
set -euo pipefail

RUN_EASYEFFECTS=1
RUN_WEBCAM=1
for arg in "$@"; do
  case "${arg}" in
    --no-easyeffects) RUN_EASYEFFECTS=0 ;;
    --no-webcam)      RUN_WEBCAM=0 ;;
  esac
done

ACP_SRC="/usr/share/alsa-card-profile/mixer/paths"
ACP_DST="${HOME}/.config/alsa-card-profile/paths"
LADSPA_DIR="${HOME}/.ladspa"
LADSPA_SO="${LADSPA_DIR}/libdeep_filter_ladspa.so"
DF_URL="https://github.com/Rikorose/DeepFilterNet/releases/download/v0.5.6/libdeep_filter_ladspa-0.5.6-x86_64-unknown-linux-gnu.so"
PW_CONF_DIR="${HOME}/.config/pipewire/pipewire.conf.d"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ ! -d "${ACP_SRC}" ]]; then
  echo "Error: ${ACP_SRC} not found. Is alsa-card-profile / PipeWire installed?" >&2
  exit 1
fi

echo "[1/8] Copying ALSA card profile paths to ${ACP_DST}..."
mkdir -p "$(dirname "${ACP_DST}")"
rm -rf "${ACP_DST}"
cp -r "${ACP_SRC}" "${ACP_DST}"

echo "[2/8] Patching Front Headphone / Front Mic jack detection and capping Front Mic Boost..."
python3 - "${ACP_DST}/analog-output-headphones.conf" "[Jack Front Headphone]" "state.unplugged" "unknown" \
          "${ACP_DST}/analog-input-front-mic.conf" "[Jack Front Mic]" "state.unplugged" "unknown" \
          "${ACP_DST}/analog-input-front-mic.conf" "[Element Front Mic Boost]" "volume-limit" "2" <<'EOF'
import sys

def patch_key(path: str, section: str, key: str, value: str) -> None:
    with open(path, "r", encoding="utf-8") as f:
        lines = f.readlines()

    out = []
    in_section = False
    found_key = False
    inserted = False

    for line in lines:
        stripped = line.strip()
        if stripped.startswith("[") and stripped.endswith("]"):
            if in_section and not found_key and not inserted:
                out.append(f"{key} = {value}\n")
                inserted = True
            in_section = (stripped == section)
            found_key = False
        elif in_section and stripped.startswith(key):
            found_key = True
            line = f"{key} = {value}\n"
        out.append(line)

    if in_section and not found_key and not inserted:
        out.append(f"{key} = {value}\n")

    with open(path, "w", encoding="utf-8") as f:
        f.writelines(out)

args = sys.argv[1:]
for i in range(0, len(args), 4):
    patch_key(args[i], args[i + 1], args[i + 2], args[i + 3])
EOF

echo "[3/8] Installing systemd user overrides..."
mkdir -p "${HOME}/.config/systemd/user/wireplumber.service.d" \
         "${HOME}/.config/systemd/user/pipewire.service.d"
cp "${SCRIPT_DIR}/systemd/wireplumber.service.d/override.conf" \
   "${HOME}/.config/systemd/user/wireplumber.service.d/override.conf"
cp "${SCRIPT_DIR}/systemd/pipewire.service.d/override.conf" \
   "${HOME}/.config/systemd/user/pipewire.service.d/override.conf"

echo "[4/8] Ensuring DeepFilterNet LADSPA plugin is installed..."
mkdir -p "${LADSPA_DIR}"
if [[ ! -f "${LADSPA_SO}" ]]; then
  if command -v curl >/dev/null 2>&1; then
    curl -fSL "${DF_URL}" -o "${LADSPA_SO}"
  elif command -v wget >/dev/null 2>&1; then
    wget -qO "${LADSPA_SO}" "${DF_URL}"
  else
    echo "Error: curl or wget required to download ${DF_URL}" >&2
    exit 1
  fi
fi

echo "[5/8] Installing PipeWire DeepFilterNet filter-chain config..."
TARGET_SOURCE="$(pactl list sources short 2>/dev/null | awk '/alsa_input\.pci-.*analog-stereo/{print $2; exit}' || true)"
TARGET_SOURCE="${TARGET_SOURCE:-alsa_input.pci-0000_30_00.6.analog-stereo}"
mkdir -p "${PW_CONF_DIR}"
sed -e "s|@LADSPA_PLUGIN@|${LADSPA_SO}|g" \
    -e "s|@TARGET_SOURCE@|${TARGET_SOURCE}|g" \
    "${SCRIPT_DIR}/pipewire/pipewire.conf.d/99-deepfilter-mic.conf" \
    > "${PW_CONF_DIR}/99-deepfilter-mic.conf"

echo "[6/8] Reloading systemd user daemon, restarting PipeWire / WirePlumber, and setting defaults..."
systemctl --user daemon-reload
systemctl --user restart pipewire pipewire-pulse wireplumber
sleep 2

TARGET_SINK="$(pactl list sinks short 2>/dev/null | awk '/alsa_output\.pci-.*analog-stereo/{print $2; exit}' || true)"
if [[ -n "${TARGET_SINK}" ]]; then
  pactl set-default-sink "${TARGET_SINK}" || true
  pactl set-sink-port "${TARGET_SINK}" analog-output-headphones || true
fi
pactl set-source-port "${TARGET_SOURCE}" analog-input-front-mic || true
pactl set-default-source deep_filter_mic || true

if [[ "${RUN_EASYEFFECTS}" -eq 1 && -x "${SCRIPT_DIR}/install-easyeffects.sh" ]]; then
  echo "[7/8] Installing EasyEffects equalizer, Pro-Voice-HD mic chain, and autostart..."
  "${SCRIPT_DIR}/install-easyeffects.sh"
fi

if [[ "${RUN_WEBCAM}" -eq 1 && -x "${SCRIPT_DIR}/install-webcam.sh" ]]; then
  echo "[8/8] Installing webcam V4L2 tuning and DSLR-Beauty-Cam virtual camera..."
  "${SCRIPT_DIR}/install-webcam.sh"
fi

echo "Done! Output: Headphones (Headphone-Bass-Clean) | Input: DeepFilterNet + EasyEffects (Pro-Voice-HD) | Webcam: tuned (/dev/video0) + DSLR-Beauty-Cam (/dev/video10)."

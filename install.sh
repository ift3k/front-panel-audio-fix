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
TARGET_SOURCE=""
if command -v pactl >/dev/null 2>&1; then
  TARGET_SOURCE="$(pactl list sources short 2>/dev/null | awk '/alsa_input\.pci-.*analog-stereo/{print $2; exit}' || true)"
fi
TARGET_SOURCE="${TARGET_SOURCE:-alsa_input.pci-0000_30_00.6.analog-stereo}"
mkdir -p "${PW_CONF_DIR}"
cp -a "${SCRIPT_DIR}/pipewire/pipewire.conf.d/10-clock-stability.conf" "${PW_CONF_DIR}/10-clock-stability.conf"
sed -e "s|@LADSPA_PLUGIN@|${LADSPA_SO}|g" \
    -e "s|@TARGET_SOURCE@|${TARGET_SOURCE}|g" \
    "${SCRIPT_DIR}/pipewire/pipewire.conf.d/99-deepfilter-mic.conf" \
    > "${PW_CONF_DIR}/99-deepfilter-mic.conf"

echo "[6/8] Reloading systemd user daemon, restarting PipeWire / WirePlumber, and setting defaults..."
systemctl --user daemon-reload
systemctl --user restart pipewire pipewire-pulse wireplumber
sleep 2

# Ensure the onboard ALC897 card uses Analog Stereo Duplex (not Pro Audio, which leaves the hardware DAC volume frozen)
if command -v pw-dump >/dev/null 2>&1 && command -v pw-cli >/dev/null 2>&1 && command -v wpctl >/dev/null 2>&1; then
  python3 - <<'PYEOF' || true
import json, subprocess, time

def pw_dump():
    return json.loads(subprocess.check_output(["pw-dump"], text=True))

objs = pw_dump()
card_id = None
duplex_idx = None
for o in objs:
    if o.get("type") != "PipeWire:Interface:Device":
        continue
    props = o.get("info", {}).get("props", {})
    if not str(props.get("device.name", "")).startswith("alsa_card.pci-"):
        continue
    routes = o.get("info", {}).get("params", {}).get("EnumRoute", [])
    if any(r.get("name") == "analog-output-headphones" for r in routes):
        card_id = o["id"]
        for p in o.get("info", {}).get("params", {}).get("EnumProfile", []):
            if p.get("name") == "output:analog-stereo+input:analog-stereo":
                duplex_idx = p.get("index")
        break

if card_id is not None and duplex_idx is not None:
    subprocess.run(["pw-cli", "s", str(card_id), "Profile", f"{{ index: {duplex_idx}, save: true }}"],
                   stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(1.0)

objs = pw_dump()
sink_id = source_id = df_id = None
hp_route_idx = mic_route_idx = None
for o in objs:
    if o.get("id") == card_id:
        for r in o.get("info", {}).get("params", {}).get("EnumRoute", []):
            if r.get("name") == "analog-output-headphones":
                hp_route_idx = r.get("index")
            elif r.get("name") == "analog-input-front-mic":
                mic_route_idx = r.get("index")
    if o.get("type") == "PipeWire:Interface:Node":
        props = o.get("info", {}).get("props", {})
        name = props.get("node.name", "")
        if name.startswith("alsa_output.pci-") and name.endswith(".analog-stereo"):
            sink_id = o["id"]
        elif name.startswith("alsa_input.pci-") and name.endswith(".analog-stereo"):
            source_id = o["id"]
        elif name == "deep_filter_mic":
            df_id = o["id"]

if sink_id is not None:
    if hp_route_idx is not None:
        subprocess.run(["wpctl", "set-route", str(sink_id), str(hp_route_idx)], check=False)
    subprocess.run(["wpctl", "set-default", str(sink_id)], check=False)
    subprocess.run(["wpctl", "set-mute", str(sink_id), "0"], check=False)
if source_id is not None and mic_route_idx is not None:
    subprocess.run(["wpctl", "set-route", str(source_id), str(mic_route_idx)], check=False)
if df_id is not None:
    subprocess.run(["wpctl", "set-default", str(df_id)], check=False)
PYEOF
elif command -v pactl >/dev/null 2>&1; then
  TARGET_SINK="$(pactl list sinks short 2>/dev/null | awk '/alsa_output\.pci-.*analog-stereo/{print $2; exit}' || true)"
  if [[ -n "${TARGET_SINK}" ]]; then
    pactl set-default-sink "${TARGET_SINK}" || true
    pactl set-sink-port "${TARGET_SINK}" analog-output-headphones || true
  fi
  pactl set-source-port "${TARGET_SOURCE}" analog-input-front-mic || true
  pactl set-default-source deep_filter_mic || true
fi

if [[ "${RUN_EASYEFFECTS}" -eq 1 && -x "${SCRIPT_DIR}/install-easyeffects.sh" ]]; then
  echo "[7/8] Installing EasyEffects equalizer, Pro-Voice-HD mic chain, and autostart..."
  "${SCRIPT_DIR}/install-easyeffects.sh"
fi

if [[ "${RUN_WEBCAM}" -eq 1 && -x "${SCRIPT_DIR}/install-webcam.sh" ]]; then
  echo "[8/8] Installing webcam V4L2 tuning and DSLR-Beauty-Cam virtual camera..."
  "${SCRIPT_DIR}/install-webcam.sh"
fi

echo "Done! Output: Headphones (Headphone-Bass-Clean) | Input: DeepFilterNet + EasyEffects (Pro-Voice-HD) | Webcam: tuned (/dev/video0) + DSLR-Beauty-Cam (/dev/video10)."

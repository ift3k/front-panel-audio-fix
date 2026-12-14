#!/usr/bin/env bash
set -euo pipefail

IN_DEV="${1:-/dev/video0}"
OUT_NR="${2:-10}"
OUT_DEV="/dev/video${OUT_NR}"

if [[ ! -e "${OUT_DEV}" ]]; then
  echo "Loading v4l2loopback virtual camera at ${OUT_DEV}..."
  sudo modprobe v4l2loopback devices=1 video_nr="${OUT_NR}" card_label="DSLR-Beauty-Cam" exclusive_caps=1
fi

"${HOME}/.local/bin/tune-webcam.sh" "${IN_DEV}"

# Zero-lag spatial denoise + skin smoothing + clean edge sharpen
exec ffmpeg -hide_banner -loglevel warning \
  -fflags nobuffer -flags low_delay -avioflags direct \
  -f v4l2 -input_format mjpeg -video_size 1280x720 -framerate 30 -i "${IN_DEV}" \
  -vf "bilateral=sigmaS=3.5:sigmaR=0.075,unsharp=5:5:0.45:5:5:0.0" \
  -f v4l2 -pix_fmt yuyv422 "${OUT_DEV}"

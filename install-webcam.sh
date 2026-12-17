#!/usr/bin/env bash
set -euo pipefail

export PATH="${PATH}:/usr/sbin:/sbin"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BIN_DIR="${HOME}/.local/bin"
SYSTEMD_USER_DIR="${HOME}/.config/systemd/user"
V4L2_MOD_LINE='options v4l2loopback devices=1 video_nr=10 card_label="DSLR-Beauty-Cam" exclusive_caps=1'
KVER="$(uname -r)"
HEADERS_PKG="linux-headers-${KVER}"

echo "[1/4] Checking required Debian/Ubuntu/Kali packages (v4l-utils, ffmpeg, v4l2loopback-dkms, ${HEADERS_PKG})..."
MISSING_PKGS=()
command -v v4l2-ctl >/dev/null 2>&1 || MISSING_PKGS+=(v4l-utils)
command -v ffmpeg >/dev/null 2>&1 || MISSING_PKGS+=(ffmpeg)

NEED_MOD=0
if ! modinfo v4l2loopback >/dev/null 2>&1; then
  NEED_MOD=1
  dpkg -s v4l2loopback-dkms >/dev/null 2>&1 || MISSING_PKGS+=(v4l2loopback-dkms)
fi

NEED_HEADERS=0
if [[ "${NEED_MOD}" -eq 1 && ! -e "/lib/modules/${KVER}/build" ]]; then
  NEED_HEADERS=1
fi

if (( ${#MISSING_PKGS[@]} > 0 || NEED_HEADERS == 1 )); then
  sudo apt-get update
  if [[ "${NEED_HEADERS}" -eq 1 ]]; then
    if apt-cache show "${HEADERS_PKG}" >/dev/null 2>&1; then
      MISSING_PKGS+=("${HEADERS_PKG}")
    else
      echo "Error: kernel headers package ${HEADERS_PKG} was not found in apt." >&2
      echo "If you recently upgraded the kernel, reboot into the latest kernel and re-run this script." >&2
      exit 1
    fi
  fi
  if (( ${#MISSING_PKGS[@]} > 0 )); then
    echo "Installing missing packages: ${MISSING_PKGS[*]}"
    sudo apt-get install -y "${MISSING_PKGS[@]}"
  fi
fi

if ! modinfo v4l2loopback >/dev/null 2>&1; then
  echo "Building v4l2loopback DKMS module for kernel ${KVER}..."
  if command -v dkms >/dev/null 2>&1; then
    sudo dkms autoinstall -k "${KVER}"
  fi
  if ! modinfo v4l2loopback >/dev/null 2>&1; then
    echo "Error: v4l2loopback module is still unavailable for kernel ${KVER}." >&2
    exit 1
  fi
fi

echo "[2/4] Installing webcam scripts to ${BIN_DIR}..."
mkdir -p "${BIN_DIR}"
install -m 755 "${SCRIPT_DIR}/webcam/bin/tune-webcam.sh" "${BIN_DIR}/tune-webcam.sh"
install -m 755 "${SCRIPT_DIR}/webcam/bin/dslr-cam.sh" "${BIN_DIR}/dslr-cam.sh"

echo "[3/4] Installing and enabling systemd user service tune-webcam.service..."
mkdir -p "${SYSTEMD_USER_DIR}"
install -m 644 "${SCRIPT_DIR}/webcam/systemd/tune-webcam.service" "${SYSTEMD_USER_DIR}/tune-webcam.service"
systemctl --user daemon-reload
systemctl --user enable --now tune-webcam.service

echo "[4/4] Configuring persistent v4l2loopback virtual camera (/dev/video10 DSLR-Beauty-Cam)..."
if [[ ! -f /etc/modules-load.d/v4l2loopback.conf ]] || ! grep -qx "v4l2loopback" /etc/modules-load.d/v4l2loopback.conf; then
  printf 'v4l2loopback\n' | sudo tee /etc/modules-load.d/v4l2loopback.conf >/dev/null
fi
if [[ ! -f /etc/modprobe.d/v4l2loopback.conf ]] || ! grep -Fqx "${V4L2_MOD_LINE}" /etc/modprobe.d/v4l2loopback.conf; then
  printf '%s\n' "${V4L2_MOD_LINE}" | sudo tee /etc/modprobe.d/v4l2loopback.conf >/dev/null
fi
if [[ ! -e /dev/video10 ]]; then
  sudo modprobe -r v4l2loopback 2>/dev/null || true
  sudo modprobe v4l2loopback
fi

echo "Done! Hardware V4L2 tuning is active and persists across reboots."
echo "Run ~/.local/bin/dslr-cam.sh whenever you want denoised/skin-smoothed output on /dev/video10 (DSLR-Beauty-Cam)."

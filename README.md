# Front Panel Audio, Studio Mic & Webcam Setup (Realtek ALC897 + DeepFilterNet + EasyEffects + V4L2)

Permanent, portable fix and Debian/Ubuntu/Kali auto-setup scripts for:
- Front-panel 3.5 mm headset audio & mic (Realtek ALC897 / AC'97 header without jack-sense)
- DeepFilterNet 48 kHz neural mic noise suppression + EasyEffects (`Headphone-Bass-Clean` & `Pro-Voice-HD`)
- Sunplus `1bcf:0c45` USB 2.0 webcam V4L2 tuning + zero-lag denoised/skin-smoothed virtual camera (`DSLR-Beauty-Cam`, `/dev/video10`)

## Hardware Profile & Root Cause

- **CPU / Board / Codec**: AMD Ryzen 7 5700G · MSI B450M-A PRO MAX II · Realtek **ALC897** (`snd_hda_intel` / `snd_hda_codec_alc662`)
- **Headset**: Wired HAVIT gaming headset (USB plug is **power-only for LEDs**; audio/mic use the two 3.5 mm jacks on the case front panel).
- **Webcam**: `1bcf:0c45` Sunplus Innovation Technology Inc. USB 2.0 Camera (`1280x720 @ 30fps MJPG`).
- **Root Cause**:
  1. **Missing front-panel jack sense**: The PC case front-panel header (`JAUD1`) uses AC'97 wiring or lacks working HD Audio jack-presence switches, so `Front Headphone Jack` (Node `0x1b`) and `Front Mic Jack` (Node `0x19`) report `off`. PipeWire/WirePlumber marks `Headphones` and `Front Microphone` as `not available`, mutes `Headphone`, and falls back to `Line Out` / webcam mic.
  2. **Rain-like preamp hiss & background noise**: At 100% mic volume, `Front Mic Boost` defaults to `+30.00 dB` (step `3`) on top of `Capture` (`+30.00 dB`) = `+60 dB` analog gain, creating heavy white/rain hiss and amplifying room noise.

---

## Linux Fix (Ubuntu 24.04/26.04, Kali Linux, Debian — PipeWire + WirePlumber)

This user-level setup requires **no `sudo`**, survives reboots and package updates, and sets up **DeepFilterNet** 48 kHz neural noise suppression.

### Quick Install

```bash
git clone https://github.com/ift3k/front-panel-audio-fix.git
cd front-panel-audio-fix
chmod +x install.sh install-easyeffects.sh install-webcam.sh
./install.sh
```

Standalone installers & flags for Debian/Ubuntu/Kali:

```bash
./install-easyeffects.sh        # Only EasyEffects headphone EQ + Pro-Voice-HD mic + autostart
./install-webcam.sh             # Only webcam V4L2 tuning + persistent /dev/video10 DSLR-Beauty-Cam
./install.sh --no-easyeffects   # Skip EasyEffects
./install.sh --no-webcam        # Skip webcam setup
```

### What `install.sh` Does

1. Copies `/usr/share/alsa-card-profile/mixer/paths` to `~/.config/alsa-card-profile/paths`.
2. Patches:
   - `analog-output-headphones.conf`: adds `state.unplugged = unknown` under `[Jack Front Headphone]`.
   - `analog-input-front-mic.conf`: adds `state.unplugged = unknown` under `[Jack Front Mic]` and `volume-limit = 2` (`+20.00 dB` max) under `[Element Front Mic Boost]` to stop analog preamp clipping/hiss while keeping voice loud.
3. Installs systemd user overrides (`~/.config/systemd/user/wireplumber.service.d/override.conf` and `pipewire.service.d/override.conf`) setting `ACP_PATHS_DIR=%h/.config/alsa-card-profile/paths`.
4. Downloads `libdeep_filter_ladspa.so` (`DeepFilterNet v0.5.6`) to `~/.ladspa/libdeep_filter_ladspa.so`.
5. Installs `~/.config/pipewire/pipewire.conf.d/99-deepfilter-mic.conf` (`libpipewire-module-filter-chain`, `deep_filter_mono`, `Attenuation Limit (dB) = 100`, `Post Filter Beta = 0.02`, 48 kHz mono), auto-linked to your analog mic source.
6. Restarts `pipewire`, `pipewire-pulse`, and `wireplumber`, activates `analog-output-headphones` + `analog-input-front-mic`, and sets **`Studio Noise-Cancelled Microphone (DeepFilterNet)`** (`deep_filter_mic`) as default input.
7. Runs `install-easyeffects.sh`: installs `easyeffects` and `lsp-plugins-lv2` via `apt` if missing, installs the `Headphone-Bass-Clean` output preset and `Pro-Voice-HD` input preset (`rnnoise`, `gate`, vocal depth/HD `equalizer`, `deesser`, `compressor`, `limiter`), configures silent login autostart (`~/.config/autostart/easyeffects-service.desktop`), and activates both presets.
8. Runs `install-webcam.sh`: installs `v4l-utils`, `ffmpeg`, `v4l2loopback-dkms`, and `linux-headers-$(uname -r)` if missing, installs `~/.local/bin/tune-webcam.sh` and `~/.local/bin/dslr-cam.sh`, enables `~/.config/systemd/user/tune-webcam.service` (auto-applies `auto_exposure=3`, `contrast=16`, `saturation=72`, `gamma=100`, `brightness=0`, `hue=0`, `sharpness=2`, `power_line_frequency=1` / `50 Hz` on boot), and configures persistent `v4l2loopback` (`/dev/video10`, `DSLR-Beauty-Cam`).

### Using `DSLR-Beauty-Cam` (`/dev/video10`)

Before video calls or OBS recording (ensure no app is currently holding `/dev/video0`), run:
```bash
~/.local/bin/dslr-cam.sh
```
This streams `/dev/video0` through zero-lag spatial `bilateral=sigmaS=3.5:sigmaR=0.075` (denoise + skin smoothing) and `unsharp=5:5:0.45:5:5:0.0` into `/dev/video10`. Select **`DSLR-Beauty-Cam` (`/dev/video10`)** (`1280x720`, `30fps`) in OBS/Zoom/Meet/Discord and keep OBS **Sharpen** disabled so sensor grain is not re-amplified.

> **Note for older Kali / Debian using PulseAudio (instead of PipeWire):**
> Edit `/usr/share/pulseaudio/alsa-mixer/paths/analog-output-headphones.conf` and `analog-input-front-mic.conf` with `sudo` to add `state.unplugged = unknown` under `[Jack Front Headphone]` and `[Jack Front Mic]`, cap `[Element Front Mic Boost]` with `volume-limit = 2`, then run `pulseaudio -k`.

### Switching Between Speaker and Headphones

Open **Settings → Sound** and change the **Output Device** port between:
- **Headphones** (front panel)
- **Line Out** (rear motherboard speaker)

For recording/calls, keep **Input Device** on **Studio Noise-Cancelled Microphone (DeepFilterNet)**.

---

## Alternative Linux Fix (Kernel / Driver Level, Requires `sudo`)

1. Install `alsa-tools-gui` (`sudo apt install alsa-tools-gui`) and run `hdajackretask` (or set `NO_PRESENCE` bit `0x100` on `0x19` Front Mic and `0x1b` Front HP Out via `/lib/firmware/hda-jack-retask.fw`).
2. Disable `Auto-Mute Mode` in `alsamixer` and run `sudo alsactl store` so rear `Line Out` stays usable.

---

## Windows 10 / Windows 11 Fix

1. Open **Realtek Audio Console** (or **Realtek HD Audio Manager**).
2. Go to **Device advanced settings** (or **Connector Settings**).
3. Enable **Disable front panel jack detection** (or switch **Front Panel** to **AC97 Front Panel**).
4. In **Windows Settings → System → Sound → Input → Device properties**:
   - Lower **Microphone Boost** to `+10 dB` or `+20 dB` (avoid `+30 dB`).
   - Enable **Audio Enhancements** (or use **Equalizer APO** + `deep_filter_ladspa-0.5.6-x86_64-pc-windows-msvc.dll` from DeepFilterNet releases for studio-grade noise suppression).

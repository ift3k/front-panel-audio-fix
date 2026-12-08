# Front Panel Audio & Mic Fix (Realtek ALC897 / AC'97 Front Panel)

Permanent, portable fix and documentation for PCs where the **rear motherboard speaker works**, the **front-panel wired headset gets power (RGB/LED via USB)**, **but front-panel audio output and microphone recording do not work**.

## Hardware Profile & Root Cause

- **CPU / Board / Codec**: AMD Ryzen 7 5700G · MSI B450M-A PRO MAX II · Realtek **ALC897** (`snd_hda_intel` / `snd_hda_codec_alc662`)
- **Headset**: Wired HAVIT gaming headset (USB plug is **power-only for LEDs**; audio/mic use the two 3.5 mm jacks on the case front panel).
- **Root Cause**:
  - The front-panel audio connector on the PC case is wired without working HD Audio jack-presence detection (common with **AC'97** front-panel headers or budget case PCBs connected to the motherboard's `JAUD1` header).
  - Because the codec reports `Front Headphone Jack = off` (Node `0x1b`) and `Front Mic Jack = off` (Node `0x19`), the OS assumes nothing is plugged in:
    - **Linux (PipeWire / WirePlumber)** marks `Headphones` and `Front Microphone` as `not available`, mutes `Headphone`, and falls back to `Line Out` / another mic (e.g. webcam mic).
    - **Windows** keeps front-panel output/mic disconnected until front-panel jack detection is disabled in the Realtek driver.

---

## Linux Fix (Ubuntu 24.04/26.04, Kali Linux, Debian — PipeWire + WirePlumber)

This user-level fix requires **no `sudo`**, survives reboots and package updates, and lets you switch freely between **Headphones** (front) and **Line Out** (rear speaker) in Sound Settings.

### Quick Install

```bash
chmod +x install.sh
./install.sh
```

### What `install.sh` Does

1. Copies `/usr/share/alsa-card-profile/mixer/paths` to `~/.config/alsa-card-profile/paths`.
2. Adds `state.unplugged = unknown` under `[Jack Front Headphone]` in `analog-output-headphones.conf` and `[Jack Front Mic]` in `analog-input-front-mic.conf` so PipeWire/WirePlumber never hides or mutes the front-panel ports when jack-sense reads `off`.
3. Installs systemd user overrides (`~/.config/systemd/user/wireplumber.service.d/override.conf` and `pipewire.service.d/override.conf`) setting:
   ```ini
   [Service]
   Environment="ACP_PATHS_DIR=%h/.config/alsa-card-profile/paths"
   ```
4. Reloads `systemd --user` and restarts `pipewire`, `pipewire-pulse`, and `wireplumber`.

> **Note for older Kali / Debian using PulseAudio (instead of PipeWire):**
> Edit `/usr/share/pulseaudio/alsa-mixer/paths/analog-output-headphones.conf` and `analog-input-front-mic.conf` with `sudo` to add `state.unplugged = unknown` under `[Jack Front Headphone]` and `[Jack Front Mic]`, then run `pulseaudio -k`.

### Switching Between Speaker and Headphones

Open **Settings → Sound** and change the **Output Device** port between:
- **Headphones** (front panel)
- **Line Out** (rear motherboard speaker)

Because jack detection is bypassed on the front panel, switching is manual in Sound Settings.

---

## Alternative Linux Fix (Kernel / Driver Level, Requires `sudo`)

If you prefer fixing it at the kernel `snd_hda_intel` level (works for all users and display managers):

1. Install `alsa-tools-gui` (`sudo apt install alsa-tools-gui`) and run `hdajackretask` (or create a firmware patch in `/lib/firmware/hda-jack-retask.fw` setting `NO_PRESENCE` bit `0x100` on `0x19` Front Mic and `0x1b` Front HP Out).
2. Also disable `Auto-Mute Mode` in `alsamixer` (`sudo alsactl store`), otherwise the kernel will mute the rear `Line Out` speaker permanently.

---

## Windows 10 / Windows 11 Fix

On Windows, the exact same hardware issue is solved in the Realtek audio driver:

1. Open **Realtek Audio Console** (from the Start menu or Microsoft Store; if using the older classic driver, open **Realtek HD Audio Manager** from Control Panel).
2. Go to **Device advanced settings** (or **Connector Settings** / gear icon).
3. Enable **Disable front panel jack detection** (or switch **Front Panel** from *HD Audio* to **AC97 Front Panel**).
4. Optional: Under **Playback Device**, choose whether front and rear outputs play simultaneously or as two independent streams.
5. Open **Windows Settings → System → Sound** and confirm:
   - **Output**: Realtek Audio (Headphones / Speakers)
   - **Input**: Front Mic / Headset Microphone (not your webcam mic)

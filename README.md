# SyncVold — Multi-Device Audio Volume Synchronizer for macOS

<p align="center">
  <img src="https://img.shields.io/badge/macOS-13.0%2B-blue" alt="macOS 13.0+">
  <img src="https://img.shields.io/badge/Swift-5.9%2B-orange" alt="Swift 5.9+">
  <img src="https://img.shields.io/badge/License-MIT-green" alt="License: MIT">
  <img src="https://img.shields.io/badge/Release-v1.0.0-brightgreen" alt="v1.0.0">
</p>

> **Synchronize volume across multiple audio output devices on macOS using a single master control. Built for Hackintosh 5.1 surround setups routed through [Loopback by Rogue Amoeba](https://rogueamoeba.com/loopback/), but works with any multi-output configuration.**

<p align="center">
  <img src="syncvold-ss/syncvold-gui-main.png" width="520" alt="SyncVold — Main Interface">
</p>

---

## The Problem

On a Hackintosh (or any Mac with a multi-channel audio interface), setting up **5.1 / 7.1 surround sound** typically requires splitting channels across multiple virtual audio devices using **[Loopback](https://rogueamoeba.com/loopback/)**. For example:

- **Loopback Device 1** → Front L + Front R (channels 1–2)
- **Loopback Device 2** → Center + LFE (channels 3–4)
- **Loopback Device 3** → Surround L + Surround R (channels 5–6)

The problem: **macOS treats each virtual device independently**. When you press the Volume Up/Down keys on your keyboard, only the *currently selected default output* changes volume. The other devices stay at their previous levels. You end up with mismatched volumes, where the front speakers are at 80% but the surrounds are still at 40%.

There is **no built-in way** in macOS to synchronize volume across multiple output devices simultaneously.

## The Solution

**SyncVold** hooks into macOS Core Audio and intercepts media key events to synchronize volume changes across all selected audio devices in real time. When you press Volume Up, *all* your Loopback devices adjust together. When you mute, *everything* mutes.

It operates as a lightweight menu bar daemon — no Dock icon, no window unless you want it, persistent across reboots.

---

## Features

| Feature | Description |
|:--|:--|
| **Multi-device sync** | Control volume across all selected audio outputs simultaneously |
| **Media key integration** | Native Volume +/−/Mute keys control all devices at once |
| **Per-device offsets** | Fine-tune individual device volumes ±30% relative to master |
| **Precise mode** | Toggle between 5% steps (default) and 1% steps for fine control |
| **Menu bar daemon** | Runs silently in the menu bar — no Dock icon, no window |
| **Auto-start at login** | Launches automatically with macOS — no manual startup |
| **Resume last state** | Restores previous volume level and sync state on reboot |
| **Safety mute** | When master hits 0%, all devices are forced to 0% (no stray audio) |
| **Persistent settings** | Device selection, offsets, and preferences saved to `~/Library/Application Support/SyncVold/` |
| **GUI + CLI** | Full SwiftUI interface for setup, headless CLI for automation |

---

## Requirements

- **macOS 13.0 (Ventura)** or later (Sonoma, Sequoia compatible)
- **[Loopback by Rogue Amoeba](https://rogueamoeba.com/loopback/)** — required to split multi-channel audio into separate virtual devices that SyncVold can control
- **Accessibility permission** — required for media key capture (System Settings → Privacy & Security → Accessibility → allow SyncVold)

> **Why Loopback?** macOS Core Audio exposes per-device volume controls, but multi-channel interfaces (5.1/7.1) present all channels under a single device. Loopback creates separate virtual audio devices for each channel pair, and SyncVold then synchronizes their volumes. Without Loopback (or an equivalent virtual audio router), there is nothing for SyncVold to synchronize.

---

## Installation

### Option 1: DMG (Recommended)

1. Download `SyncVold-1.0.0.dmg` from [Releases](https://github.com/yourusername/syncvold-spm/releases)
2. Open the DMG → drag **SyncVold.app** to **Applications**
3. Launch SyncVold from Applications
4. Grant Accessibility permission when prompted
5. Look for the 🔊 icon in your menu bar

### Option 2: Build from Source

```bash
git clone https://github.com/yourusername/syncvold-spm.git
cd syncvold-spm

# One-command build and install to /Applications
./build-and-install.sh

# Or build manually
swift build -c release
./create-app-bundle.sh
cp -R .build/release/SyncVold.app /Applications/
```

### Option 3: CLI Only (headless, launchd daemon)

```bash
git clone https://github.com/yourusername/syncvold-spm.git
cd syncvold-spm

# List available audio devices
swift run syncvold-cli --list

# Install as launchd daemon with specific targets
./install.sh --targets "Loopback Front,Loopback Surround" --follow --keys --step 0.05
```

---

## Setup Guide (5.1 Surround with Loopback)

This is the primary use case SyncVold was built for. Follow these steps to get synchronized 5.1 volume control on a Hackintosh.

### Step 1: Configure Loopback

In [Loopback](https://rogueamoeba.com/loopback/), create virtual devices for each channel pair of your audio interface:

| Loopback Device | Channels | Purpose |
|:--|:--|:--|
| `Surround Front` | 1–2 | Front Left + Front Right |
| `Surround Center` | 3–4 | Center + LFE (subwoofer) |
| `Surround Rear` | 5–6 | Surround Left + Surround Right |

Route your physical output (e.g., `ALC1150 Audio`, `USB DAC`, etc.) as the source, and map the channel pairs to each virtual device.

### Step 2: Configure SyncVold

1. Launch SyncVold (it appears in the menu bar as 🔊)
2. Click the icon → **Show Settings**
3. You will see all your audio devices listed — including the Loopback virtual devices
4. **Check** each Loopback device you want to synchronize
5. (Optional) Adjust **per-device offsets** — e.g., set the Center/LFE device to −10% if dialogue is too loud
6. Click **Start Sync**
7. (Optional) Enable **"Sync ALL audio outputs"** to auto-select everything

### Step 3: Use It

- Press **Volume Up/Down** on your keyboard — all selected devices adjust together
- Press **Mute** — all devices go to 0%
- The master volume slider in the SyncVold window also controls all devices
- Close the window — SyncVold continues running in the menu bar

<p align="center">
  <img src="syncvold-ss/syncvold-gui-syncing.png" width="520" alt="SyncVold — Syncing Active">
</p>

---

## CLI Usage

The CLI binary (`syncvold-cli`) can run standalone without the GUI, controlled entirely via command-line arguments. Ideal for headless setups, scripts, or launchd daemons.

```bash
# List all audio output devices
syncvold-cli --list

# Sync volume: follow the default output device's volume changes
syncvold-cli --targets "Loopback Front,Loopback Rear" --follow

# Sync volume: use media keys with 5% step
syncvold-cli --targets "Loopback Front,Loopback Rear" --keys --step 0.05

# Combined: follow + keys
syncvold-cli --targets "Loopback Front,Loopback Rear" --follow --keys
```

### CLI Arguments

| Flag | Description |
|:--|:--|
| `--list` | Print all audio output devices and exit |
| `--targets "A,B"` | Comma-separated device names or UIDs to sync |
| `--follow` | Mirror the default output device's volume changes to targets |
| `--keys` | Intercept media Volume +/−/Mute keys and apply to all targets |
| `--step 0.05` | Volume increment per key press (default: 0.05 = 5%) |
| `--no-follow` | Disable follow mode (use keys only) |

### launchd Daemon (auto-start at boot)

Use the included install script to register SyncVold as a launchd user agent:

```bash
./install.sh --targets "Loopback Front,Loopback Center,Loopback Rear" --follow --keys

# To uninstall the daemon:
./uninstall.sh
```

This creates a `com.terabitlab.syncvold` LaunchAgent that starts automatically at login and restarts on crash.

---

## Architecture

```
syncvold-spm/
├── Package.swift                  Swift Package Manager manifest
├── Sources/
│   ├── CLI/
│   │   └── main.swift             Headless CLI binary (syncvold-cli)
│   ├── GUI/
│   │   ├── App.swift              SwiftUI app + AppDelegate + VolumeController
│   │   └── Settings.swift         Persistent settings (JSON, ~/Library/Application Support/)
│   └── Shared/
│       └── CoreAudioLib.swift     Core Audio HAL wrapper (device enumeration, volume R/W)
├── build-and-install.sh           Build release + install to /Applications
├── create-app-bundle.sh           Create .app bundle from Swift build output
├── create-dmg.sh                  Package .app into distributable .dmg
├── install.sh                     Install CLI as launchd daemon
├── uninstall.sh                   Remove launchd daemon
└── syncvold-ss/                   Screenshots
```

### How It Works

1. **Device Enumeration** — `CoreAudioCtl` queries the Audio Hardware Abstraction Layer (HAL) via `AudioObjectGetPropertyData` to enumerate all output devices with their names, UIDs, and channel configurations.

2. **Volume Read/Write** — Volume is read and written per-device using `kAudioDevicePropertyVolumeScalar` (0.0–1.0 range). The code tries the master channel first (`kAudioObjectPropertyElementMain`), then falls back to channels 1+2 individually for devices that don't expose a master control.

3. **Follow Mode** — An `AudioObjectPropertyListenerBlock` is registered on the default output device's volume property. When macOS changes the volume (via slider, keys, or Control Center), the callback fires and SyncVold propagates the new value to all target devices.

4. **Media Key Interception** — The GUI uses `NSEvent.addGlobalMonitorForEvents(matching: .systemDefined)` to capture `NX_KEYTYPE_SOUND_UP`, `NX_KEYTYPE_SOUND_DOWN`, and `NX_KEYTYPE_MUTE` events. The CLI uses `CGEvent.tapCreate` for the same purpose. Both require Accessibility permission.

5. **Per-Device Offsets** — Each selected device can have a volume offset (−30% to +30%). When the master volume is set, each device receives `master + offset`, clamped to [0.0, 1.0]. This allows compensating for louder/quieter devices in the system.

6. **Safety Mute** — When master volume reaches exactly 0%, all devices are forced to 0.0 regardless of offsets. This prevents a positive-offset device from still producing sound when the user intends silence.

---

## Screenshots

| Main Interface | Syncing Active |
|:--:|:--:|
| ![Main](syncvold-ss/syncvold-gui-main.png) | ![Syncing](syncvold-ss/syncvold-gui-syncing.png) |

---

## Troubleshooting

### Volume keys don't affect Loopback devices
- Ensure SyncVold has **Accessibility permission**: System Settings → Privacy & Security → Accessibility → SyncVold ✅
- Verify the Loopback devices are **checked** in SyncVold's device list
- Click **Start Sync** (the green indicator should appear)

### "No audio devices found"
- Make sure Loopback is running and its virtual devices are active
- Click **Refresh** in SyncVold to re-scan devices
- Run `syncvold-cli --list` to see what Core Audio reports

### Volume snaps back after changing
- This happens when Follow mode mirrors the default device, which may have a different volume. Make sure the Loopback device you want to control is set as the default output, or disable Follow mode.

### SyncVold doesn't start at login
- Check System Settings → General → Login Items → make sure SyncVold is listed
- The app uses AppleScript to register itself as a login item on first launch

---

## Credits

- Built by [TerabitLab](https://terabitlab.com) — efficient Moldovan engineering, wallet-friendly.
- Uses Apple's Core Audio HAL API (no private APIs, no SIP-breaking hacks)
- Requires [Loopback by Rogue Amoeba](https://rogueamoeba.com/loopback/) for virtual audio routing

---

## License

[MIT License](LICENSE) — use it, fork it, sell it, whatever. The code is provided as-is.

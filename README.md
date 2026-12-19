# Lenovo LOQ 15IRX9 internal microphone fix

Arch Linux setup for the built-in microphone on a Lenovo LOQ 15IRX9. The laptop mic works on Windows, but on a stock Linux session it was over-gained, easy to leave unselected, and missing noise suppression. This repo contains the working user-session fix.

## What you get

- Built-in microphone selected as the default input
- Capture gain set to a usable level (`24%`)
- WebRTC noise suppression and high-pass filtering
- Automatic restore after reboot and login

No root access is required.

## Requirements

- Arch Linux with PipeWire: `pipewire`, `pipewire-pulse`, `wireplumber`
- Realtek ALC257, codec SSID `17aa:3cb2`
- Built-in source named `alsa_input.pci-0000_00_1f.3.analog-stereo`

Confirm the hardware:

```bash
cat /sys/class/dmi/id/product_version
head /proc/asound/card0/codec#0
pactl list sources short
```

Expected on this model:

- `LOQ 15IRX9`
- `Codec: Realtek ALC257`
- `Subsystem Id: 0x17aa3cb2`

If the PipeWire source names differ, edit `RAW_SOURCE` and `SPEAKER_SINK` in `loq-internal-mic.sh`.

## Quick start

From this directory:

```bash
mkdir -p ~/.local/bin ~/.config/systemd/user
cp loq-internal-mic.sh ~/.local/bin/loq-internal-mic.sh
cp loq-internal-mic.service ~/.config/systemd/user/loq-internal-mic.service
chmod +x ~/.local/bin/loq-internal-mic.sh
systemctl --user daemon-reload
systemctl --user enable --now loq-internal-mic.service
```

Then check:

```bash
systemctl --user is-enabled loq-internal-mic.service
pactl get-default-source
pactl get-source-volume alsa_input.pci-0000_00_1f.3.analog-stereo
```

Expected:

- service: `enabled`
- default source: `internal_mic_clean`
- raw mic volume: `24%`

## Verify with a spoken check

Sit at a normal distance from the laptop and read this aloud:

> The quick brown fox jumps over the lazy dog. I am testing the Lenovo laptop microphone on Linux. One, two, three, four, five. My voice should sound clear and natural, with the words easy to understand.

Record and play it back:

```bash
ffmpeg -f pulse -i internal_mic_clean -t 15 -ac 2 -ar 48000 mic-test.wav
pw-play mic-test.wav
```

Speech peaks should land around **-12 to -3 dBFS**, with no clipping. If the recording clips, lower `RAW_VOLUME` in the script to `20%` or `22%`. If speech is too quiet, raise it toward `28%`. Then run:

```bash
systemctl --user restart loq-internal-mic.service
```

## Persistence

Yes. The fix survives reboot after login.

1. Log in to the graphical session.
2. `loq-internal-mic.service` starts with the user systemd instance.
3. The script waits for PipeWire, sets 24% gain, recreates `internal_mic_clean`, and selects it as the default source.

This machine uses `Linger=no`, so the service starts at login. That is enough, because the microphone is needed after login.

After a reboot, confirm with the same commands in [Quick start](#quick-start).

## Repository files

| File | Purpose |
| --- | --- |
| `README.md` | Setup and troubleshooting notes |
| `loq-internal-mic.sh` | Sets gain, loads noise suppression, selects the cleaned mic |
| `loq-internal-mic.service` | Runs the script at login |

Installed locations on the fixed laptop:

| Path | Role |
| --- | --- |
| `~/.local/bin/loq-internal-mic.sh` | Helper script |
| `~/.config/systemd/user/loq-internal-mic.service` | Login service |
| `~/.local/state/wireplumber/` | Remembers default source and route volume |

WirePlumber state alone is not enough. After reboot, the cleaned source exists only after the login service recreates it.

## How the script works

`loq-internal-mic.sh` does five things:

1. Waits until PipeWire exposes the built-in analog mic.
2. Unmutes that mic and sets capture volume to `24%`.
3. Loads PipeWire `module-echo-cancel` with WebRTC noise suppression and a high-pass filter.
4. Publishes the cleaned source as `internal_mic_clean` / **Internal Microphone**.
5. Makes that cleaned source the default input, and keeps laptop speakers as the default output.

The same actions can be run by hand:

```bash
pactl set-source-mute alsa_input.pci-0000_00_1f.3.analog-stereo 0
pactl set-source-volume alsa_input.pci-0000_00_1f.3.analog-stereo 24%

pactl load-module module-echo-cancel \
  source_name=internal_mic_clean \
  source_master=alsa_input.pci-0000_00_1f.3.analog-stereo \
  sink_name=internal_aec_sink \
  sink_master=alsa_output.pci-0000_00_1f.3.analog-stereo \
  aec_method=webrtc \
  rate=48000 \
  channels=2 \
  source_properties=device.description=Internal_Microphone \
  sink_properties=device.description=Internal_AEC_Sink \
  aec_args="webrtc.noise_suppression=true webrtc.high_pass_filter=true webrtc.gain_control=false webrtc.voice_detection=true"

pactl set-default-sink alsa_output.pci-0000_00_1f.3.analog-stereo
pactl set-default-source internal_mic_clean
```

Manual `pactl load-module` changes last only until PipeWire/Pulse restarts. The systemd user service is what makes them persist.

## Diagnosis notes

The microphone hardware was already working. Three Linux issues stacked together.

### 1. Generic kernel fallback

Boot logs showed:

```text
snd_hda_codec_alc269 hdaudioC0D0: ALC257: picked fixup  for PCI SSID 17aa:0000
snd_hda_codec_alc269 hdaudioC0D0: autoconfig for ALC257: ...
      Internal Mic=0x12
      Mic=0x19
```

The empty fixup and `17aa:0000` mean the driver used generic ALC257 handling. Autoconfig still found the internal mic pin.

Useful checks:

```bash
journalctl -b -k | grep -E 'ALC257|Internal Mic|autoconfig'
grep -A12 'Node 0x08 \[Audio Input\]' /proc/asound/card0/codec#0
grep -A10 'Internal Mic Boost Volume' /proc/asound/card0/codec#0
```

### 2. Capture gain was far too high

Before the fix, the codec capture amplifier was at maximum (`0x3f`). A short room recording already hit **0.0 dBFS** and clipped.

| Raw volume | Capture amp | Ambient RMS | Result |
| --- | --- | --- | --- |
| 65% | `0x3f` | about -11 dBFS | clipped even in a quiet room |
| 32% | `0x3f` | about -26 dBFS | still too hot |
| **24%** | **`0x35`** | about **-36 dBFS** | speech peaks stayed below clipping |
| 20% | `0x2f` | about -41 dBFS | clean, a bit quieter |

### 3. USB mic became the default source

While a USB audio adapter was plugged in, PipeWire selected that device as the default input. The built-in mic still needed the gain and noise-suppression fix after the adapter was removed.

Windows also applies Lenovo / Nahimic-style processing. Linux needs the userspace noise suppression in this repo to get closer to that result.

## Machine used for this fix

| Item | Value |
| --- | --- |
| Laptop | Lenovo LOQ 15IRX9 |
| DMI product | `83DV` |
| Board | `LNVNB161216` |
| CPU / GPU | Intel Core i7-13650HX, NVIDIA RTX 4060 |
| Kernel | `6.18.65-1-lts` |
| Audio server | PipeWire 1.6.11, `pipewire-pulse`, WirePlumber |
| Analog codec | Realtek ALC257 |
| Codec SSID | `17aa:3cb2` |
| PCI SSID | `17aa:3808` |
| Internal mic pin | ALC257 node `0x12` |

Spoken-check results on this laptop after the fix:

| Check | Raw mic at 24% | Cleaned source `internal_mic_clean` |
| --- | --- | --- |
| Peak | about -3 dBFS | about -5 dBFS |
| Clipping | none | none |
| Speech level | about -23 dBFS RMS | about -26 dBFS RMS |
| Noise | voice present, room/fan noise still audible | rumble filtered; background noise reduced |

## Revert

```bash
systemctl --user disable --now loq-internal-mic.service
pactl unload-module module-echo-cancel
pactl set-default-source alsa_input.pci-0000_00_1f.3.analog-stereo
rm -f ~/.local/bin/loq-internal-mic.sh
rm -f ~/.config/systemd/user/loq-internal-mic.service
systemctl --user daemon-reload
```

## Optional kernel follow-up

A complete upstream fix would add a Realtek quirk for codec SSID `17aa:3cb2`. That is separate from this userspace setup. The microphone is usable without that patch, because autoconfig already exposes `Internal Mic=0x12`.

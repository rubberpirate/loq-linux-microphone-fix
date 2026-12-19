#!/usr/bin/env bash
# Keep the Lenovo LOQ built-in microphone usable:
# sane capture gain + WebRTC noise suppression as the default source.
set -euo pipefail

RAW_SOURCE="alsa_input.pci-0000_00_1f.3.analog-stereo"
CLEAN_SOURCE="internal_mic_clean"
SPEAKER_SINK="alsa_output.pci-0000_00_1f.3.analog-stereo"
RAW_VOLUME="24%"

ready=0
for _ in $(seq 1 80); do
  if pactl info >/dev/null 2>&1 && pactl list sources short | grep -q "$RAW_SOURCE"; then
    ready=1
    break
  fi
  sleep 0.25
done

if [[ "$ready" -ne 1 ]]; then
  echo "PipeWire source $RAW_SOURCE did not appear" >&2
  exit 1
fi

pactl set-source-mute "$RAW_SOURCE" 0 || true
pactl set-source-volume "$RAW_SOURCE" "$RAW_VOLUME" || true

if ! pactl list sources short | grep -q "$CLEAN_SOURCE"; then
  pactl load-module module-echo-cancel \
    source_name="$CLEAN_SOURCE" \
    source_master="$RAW_SOURCE" \
    sink_name=internal_aec_sink \
    sink_master="$SPEAKER_SINK" \
    aec_method=webrtc \
    rate=48000 \
    channels=2 \
    source_properties=device.description=Internal_Microphone \
    sink_properties=device.description=Internal_AEC_Sink \
    aec_args="webrtc.noise_suppression=true webrtc.high_pass_filter=true webrtc.gain_control=false webrtc.voice_detection=true" \
    >/dev/null
fi

pactl set-default-sink "$SPEAKER_SINK" || true
pactl set-default-source "$CLEAN_SOURCE" || true
pactl set-source-mute "$CLEAN_SOURCE" 0 || true

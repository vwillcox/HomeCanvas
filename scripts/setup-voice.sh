#!/usr/bin/env bash
# Sets up voice control's speech engine: a Python of its own with sherpa-onnx
# in it, and the two Moonshine recognisers; and the two models the note
# taker uses as well, Silero's speech finder and a voiceprint model for
# telling who said what. Everything goes in ~/.local/share/homecanvas/voice;
# nothing needs root but the two system packages it may ask for
# (python3-venv and pw-record).
#
#   bash scripts/setup-voice.sh          set up, or finish setting up
#   bash scripts/setup-voice.sh --check  say what is there; change nothing
#
# Safe to run again: what is already there is kept.
set -euo pipefail

V="$HOME/.local/share/homecanvas/voice"
MODELS="https://github.com/k2-fsa/sherpa-onnx/releases/download/asr-models"
NAMES="sherpa-onnx-moonshine-base-en-int8 sherpa-onnx-moonshine-tiny-en-int8"
# The note taker's (deploy/meeting_recorder.py), each a single file: Silero's
# voice activity detector, which finds where speech starts and stops, and
# 3D-Speaker's CAM++ (English, VoxCeleb), which makes voiceprints.
# "recongition" is the release's own spelling.
VOICEPRINTS="https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models"
FILES="$MODELS/silero_vad.onnx $VOICEPRINTS/3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx"

have_engine() { [ -x "$V/venv/bin/python" ] && "$V/venv/bin/python" -c 'import sherpa_onnx, numpy' 2>/dev/null; }
have_model() { [ -f "$V/models/$1/tokens.txt" ]; }
have_file() { [ -s "$V/models/$1" ]; }

if [ "${1:-}" = --check ]; then
  missing=0
  command -v pw-record >/dev/null && echo "ok pw-record" || { echo "missing pw-record"; missing=1; }
  have_engine && echo "ok engine" || { echo "missing engine"; missing=1; }
  for m in $NAMES; do
    have_model "$m" && echo "ok $m" || { echo "missing $m"; missing=1; }
  done
  # Not counted as missing: voice control works without these, and the
  # note taker says for itself when they aren't there.
  for u in $FILES; do
    f=$(basename "$u")
    have_file "$f" && echo "ok $f" || echo "missing $f (only the note taker needs it)"
  done
  exit "$missing"
fi

pkg_install() {
  if command -v apt-get >/dev/null; then sudo DEBIAN_FRONTEND=noninteractive apt-get install -y "$@"
  elif command -v dnf >/dev/null; then sudo dnf install -y "$@"
  elif command -v pacman >/dev/null; then sudo pacman -S --needed --noconfirm "$@"
  elif command -v zypper >/dev/null; then sudo zypper --non-interactive install "$@"
  else return 1
  fi
}

mkdir -p "$V/models"

if ! command -v pw-record >/dev/null; then
  echo "Installing pw-record (reads the microphone)"
  if command -v apt-get >/dev/null; then pkg_install pipewire-bin; else pkg_install pipewire; fi
fi

if have_engine; then
  echo "The speech engine is already set up"
else
  echo "Making a Python for the speech engine"
  if ! python3 -m venv "$V/venv" 2>/dev/null; then
    # Debian and Raspberry Pi OS keep venv's pip in a package of its own.
    rm -rf "$V/venv"
    command -v apt-get >/dev/null && pkg_install python3-venv
    python3 -m venv "$V/venv"
  fi
  echo "Installing sherpa-onnx (a few minutes on a Pi)"
  "$V/venv/bin/pip" install --quiet --upgrade pip
  "$V/venv/bin/pip" install --quiet sherpa-onnx numpy
  have_engine || { echo "sherpa-onnx did not install" >&2; exit 1; }
fi

for m in $NAMES; do
  if have_model "$m"; then
    echo "Already downloaded: $m"
  else
    echo "Downloading $m"
    curl -fsSL "$MODELS/$m.tar.bz2" | tar xj -C "$V/models"
    have_model "$m" || { echo "$m did not unpack" >&2; exit 1; }
  fi
done

for u in $FILES; do
  f=$(basename "$u")
  if have_file "$f"; then
    echo "Already downloaded: $f"
  else
    echo "Downloading $f"
    # Under another name until it's all there, so half a file is never
    # taken for a model the next time.
    curl -fsSL -o "$V/models/$f.part" "$u"
    mv "$V/models/$f.part" "$V/models/$f"
  fi
done

echo "Voice control is ready"

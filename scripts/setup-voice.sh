#!/usr/bin/env bash
# Sets up voice control's speech engine: a Python of its own with sherpa-onnx
# in it, and the recognisers: tinyasr's model (its library comes with
# HomeCanvas, in deploy/tinyasr) and Moonshine; and the two models the note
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
BASE=sherpa-onnx-moonshine-base-en-int8
# In tinyasr's place, where there is no tinyasr for the machine.
SMALL=sherpa-onnx-moonshine-tiny-en-int8
HERE=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# From the commit deploy/tinyasr's libraries were built from. Each: what it's
# called there, what it's called here (deploy/tiny_asr.py), its checksum.
TINYASR="https://raw.githubusercontent.com/dkaraush/tinyasr/c2e03f26442ab2e4b9e14c3919a85eede2f86d84/models"
TINYASR_FILES="en-ru-uk.tzf tinyasr-en-ru-uk.tzf 5215d4e6c90b9c119f1267862d83833ba5b6ea9c28c5df4ebefe4265e26f2f53
silero_vad.onnx tinyasr-silero-vad.onnx 4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13"
# The note taker's (deploy/meeting_recorder.py), each a single file: Silero's
# voice activity detector, which finds where speech starts and stops, and
# 3D-Speaker's CAM++ (English, VoxCeleb), which makes voiceprints.
# "recongition" is the release's own spelling.
VOICEPRINTS="https://github.com/k2-fsa/sherpa-onnx/releases/download/speaker-recongition-models"
FILES="$MODELS/silero_vad.onnx $VOICEPRINTS/3dspeaker_speech_campplus_sv_en_voxceleb_16k.onnx"

have_engine() { [ -x "$V/venv/bin/python" ] && "$V/venv/bin/python" -c 'import sherpa_onnx, numpy' 2>/dev/null; }
have_model() { [ -f "$V/models/$1/tokens.txt" ]; }
have_file() { [ -s "$V/models/$1" ]; }
# Whether tinyasr's library runs here: there is one for the machine, and the
# system is new enough for it.
tinyasr_runs() {
  python3 -I -c 'import ctypes, sys; ctypes.CDLL(sys.argv[1])' \
    "$HERE/deploy/tinyasr/$(uname -m)/libtinyasr.so" 2>/dev/null
}
have_tinyasr() { have_file tinyasr-en-ru-uk.tzf && have_file tinyasr-silero-vad.onnx && tinyasr_runs; }

if [ "${1:-}" = --check ]; then
  missing=0
  command -v pw-record >/dev/null && echo "ok pw-record" || { echo "missing pw-record"; missing=1; }
  have_engine && echo "ok engine" || { echo "missing engine"; missing=1; }
  have_model "$BASE" && echo "ok $BASE" || { echo "missing $BASE"; missing=1; }
  # Either will do: a panel set up before tinyasr has the small Moonshine.
  if have_tinyasr; then echo "ok tinyasr"
  elif have_model "$SMALL"; then
    echo "ok $SMALL"
    ! tinyasr_runs || echo "missing tinyasr (hears better: run this without --check to add it)"
  elif tinyasr_runs; then echo "missing tinyasr"; missing=1
  else echo "missing $SMALL"; missing=1
  fi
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

NAMES=$BASE
if tinyasr_runs; then
  while read -r there f sum; do
    if have_file "$f"; then
      echo "Already downloaded: $f"
      continue
    fi
    echo "Downloading $f"
    curl -fsSL -o "$V/models/$f.gz.part" "$TINYASR/$there.gz"
    echo "$sum  $V/models/$f.gz.part" | sha256sum --check --status ||
      { rm -f "$V/models/$f.gz.part"; echo "$f did not download whole" >&2; exit 1; }
    gunzip -c "$V/models/$f.gz.part" >"$V/models/$f.part"
    mv "$V/models/$f.part" "$V/models/$f"
    rm -f "$V/models/$f.gz.part"
  done <<<"$TINYASR_FILES"
else
  echo "There is no tinyasr for this machine: the small Moonshine is used instead"
  NAMES="$BASE $SMALL"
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

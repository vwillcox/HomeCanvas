#!/usr/bin/env bash
# Builds libtinyasr.so for this machine from the pinned source, into
# deploy/tinyasr/<machine>/. Needs Rust (cargo), curl and tar.
# Not run by the installer: the built libraries are kept in the repository.
#
# Build on the oldest system it should run on: it needs at least the glibc
# it was linked with, or 2.34.
set -euo pipefail
COMMIT=c2e03f26442ab2e4b9e14c3919a85eede2f86d84
HERE=$(cd "$(dirname "$0")" && pwd)
WORK=$(mktemp -d)
echo "Building in $WORK"
cd "$WORK"
RAW="https://raw.githubusercontent.com/dkaraush/tinyasr/$COMMIT"
# File by file: the whole repository is 2 GB of models.
FILES="Cargo.toml src/compat.rs src/context.rs src/fbank.rs src/ffi.rs src/file.rs
  src/kernels.rs src/lib.rs src/lid/ffi.rs src/lid/gemm.rs src/lid/mod.rs src/model.rs
  src/no_std_runtime.rs src/onnx.rs src/par.rs src/pool.rs src/session.rs src/text.rs
  src/tinypar.rs src/vad.rs src/zapformer.rs"
for f in $FILES; do curl -fsSL --create-dirs -o "$f" "$RAW/$f"; done
cargo rustc --release --features c-api --crate-type cdylib
mkdir -p "$HERE/$(uname -m)"
strip -o "$HERE/$(uname -m)/libtinyasr.so" target/release/libtinyasr.so
echo "Built $HERE/$(uname -m)/libtinyasr.so; $WORK can be deleted"

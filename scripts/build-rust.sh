#!/usr/bin/env bash

if [ "$#" -lt 4 ]
then
    echo "Usage:"
    echo "Args: $*"
    echo "path/to/build-scripts/build-rust.sh <CARGO_DIR> <FFI_TARGET> <TOOLCHAIN_VERSION> <TARGET>..."
    exit 1
fi

# cargo dir
CARGO_DIR=$1
# what to pass to cargo build -p, e.g. saltyrtc-task-relayed-data-ffi
FFI_TARGET=$2
# Rust version to build with, installed with the targets beforehand (see `mise run saltyrtc-rust`)
TOOLCHAIN_VERSION=$3
shift 3
# targets to build for, e.g. aarch64-apple-ios
TARGETS=("$@")

set -euvx

# Build

cd "$CARGO_DIR"

for TARGET in "${TARGETS[@]}"
do
    mise exec rust@$TOOLCHAIN_VERSION -- cargo build --locked -p $FFI_TARGET --lib --release --target $TARGET
done

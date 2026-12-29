#!/bin/sh
# Install bench.fish into the fish conf.d directory and check optional tools.
set -eu

SRC=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)/bench.fish
DEST="${XDG_CONFIG_HOME:-$HOME/.config}/fish/conf.d/bench.fish"

if ! command -v fish >/dev/null 2>&1; then
    echo "error: fish is not installed" >&2
    exit 1
fi

fish --no-execute "$SRC" || exit 1
mkdir -p "$(dirname -- "$DEST")"
cp "$SRC" "$DEST"
echo "installed: $DEST"

missing=0
for t in inxi sensors sysbench 7z stress-ng fio vkmark glmark2 cyclictest systemd-analyze btrfs column; do
    if ! command -v "$t" >/dev/null 2>&1; then
        echo "missing optional tool: $t"
        missing=1
    fi
done
if [ "$missing" -eq 1 ]; then
    echo "missing tools are recorded as 'nan' during a run"
fi

echo "open a new fish shell or run: source $DEST"

#!/usr/bin/env bash
set -euo pipefail

# Avoid stacking multiple slurp overlays if triggered twice
if pgrep -x slurp >/dev/null 2>&1; then
    exit 0
fi

OUT_DIR="${HOME}/Pictures/Screenshots"
mkdir -p "${OUT_DIR}"

GEOM="$(slurp -b '#19172488' -c '#ebbcbaee' -w 2)" || exit 0
[[ -n "${GEOM}" ]] || exit 0

FILE="${OUT_DIR}/screenshot-$(date +%Y-%m-%d_%H-%M-%S).png"
grim -g "${GEOM}" "${FILE}"
wl-copy --type image/png < "${FILE}"

qs ipc call osd screenshot >/dev/null 2>&1 || true

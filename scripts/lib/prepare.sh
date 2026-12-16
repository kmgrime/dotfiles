#!/usr/bin/env bash
# One xargs worker. Only a successful check/download publishes a result.
set -euo pipefail
stage=$1 os=$2 arch=$3 check=$4 force=$5 tool=$6
lib=${0%/*}
exec 2>"$stage/$tool.err"
# shellcheck source=common.sh
source "$lib/common.sh"
# shellcheck source=releases.sh
source "$lib/releases.sh"
# shellcheck source=tools.sh
source "$lib/tools.sh"

prepare_binary "$tool" > "$stage/$tool.pending"
mv "$stage/$tool.pending" "$stage/$tool.out"

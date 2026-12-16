#!/bin/sh
set -eu

# Rose Pine Moon: use procfs on Linux and the page size reported by vm_stat on macOS.
avg=0
used_k=0
if [ -r /proc/loadavg ] && [ -r /proc/meminfo ]; then
  set -- /proc/loadavg /proc/meminfo
else
  set --
  avg=$(sysctl -n vm.loadavg | awk '{printf "%.2f", $2}')
  used_k=$(vm_stat | awk -v total="$(sysctl -n hw.memsize)" '
    NR == 1 { page = $8 }
    /^Pages (free|inactive|speculative):/ { available += $NF }
    END { printf "%.0f", (total - page * available) / 1024 }')
fi
df -Pk / | exec awk -v avg="$avg" -v used_k="$used_k" '
FNR == NR && NR == 2 {
  used_g  = int(($3 + 1048575) / 1048576)
  avail_g = int(($4 + 1048575) / 1048576)
  disk = used_g "/" avail_g "GB"
  next
}
FILENAME == "/proc/loadavg" {
  avg = sprintf("%.2f", $1)
  next
}
FILENAME == "/proc/meminfo" {
  if ($1 == "MemTotal:")          mt = $2
  else if ($1 == "MemAvailable:") ma = $2
  else if ($1 == "MemFree:")      mf = $2
  else if ($1 == "Buffers:")      mb = $2
  else if ($1 == "Cached:")       mc = $2
}
END {
  avail = (ma > 0) ? ma : (mf + mb + mc)
  if (mt > 0) used_k = mt - avail
  if (used_k < 0) used_k = 0
  if (used_k >= 10485760)     mem = sprintf("%.0fGi", used_k / 1048576)
  else if (used_k >= 1048576) mem = sprintf("%.1fGi", used_k / 1048576)
  else                        mem = sprintf("%dMi", int(used_k / 1024))
  printf "#[bg=default,fg=#3e8fb0] %s  #[fg=#9ccfd8] %s #[fg=#ea9a97,bold]  %s", avg, mem, disk
}
' - "$@"

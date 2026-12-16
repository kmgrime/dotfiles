#!/bin/sh
set -euf

# Minimal per-pane coding agent status -> per-window tmux badge (POSIX sh, 2 tmux calls).
# Usage:
#   agent-status.sh set <pane_id> <working|waiting|done|error|idle>
#   agent-status.sh clear <pane_id>
#   agent-status.sh refresh <window_id>

cmd="${1:-}"
target="${2:-}"
state="${3:-}"

[ -n "$cmd" ] && [ -n "$target" ] || exit 0

is_pane_id() {
  case "$1" in
    %*[!0-9]*|%|"") return 1 ;;
    %*) return 0 ;;
    *) return 1 ;;
  esac
}

is_win_id() {
  case "$1" in
    @*[!0-9]*|@|"") return 1 ;;
    @*) return 0 ;;
    *) return 1 ;;
  esac
}

update_window() {
  t_pane="$1"
  new_state="$2"
  list_target="$3"

  # Single tmux query: all panes in the target window + all attached clients.
  info="$(tmux list-panes -t "$list_target" -F 'P #{window_id} #{pane_id} #{&&:#{pane_active},#{&&:#{window_active},#{session_attached}}} #{@agent_pane_state}' \; list-clients -F 'C #{client_name}' 2>/dev/null)" || exit 0
  [ -n "$info" ] || exit 0

  win_id=""
  best=""
  best_rank=0
  eff_state="$new_state"
  clients=""
  while read -r kind w p vis st; do
    if [ "$kind" = "P" ]; then
      [ -z "$win_id" ] && win_id="$w"

      if [ -n "$t_pane" ] && [ "$p" = "$t_pane" ]; then
        if [ "$new_state" = "clear" ]; then
          eff_state="clear"
          st=""
        else
          if [ "$new_state" = "done" ] && [ "$vis" = "1" ]; then
            eff_state="idle"
          fi
          st="$eff_state"
        fi
      fi

      case "$st" in
        waiting) r=5 ;;
        error)   r=4 ;;
        working) r=3 ;;
        done)    r=2 ;;
        idle)    r=1 ;;
        *)       r=0 ;;
      esac
      if [ "$r" -gt "$best_rank" ]; then
        best_rank="$r"
        best="$st"
      fi
    elif [ "$kind" = "C" ] && [ -n "$w" ]; then
      clients="${clients}${clients:+ }$w"
    fi
  done <<EOF
$info
EOF

  [ -n "$win_id" ] || exit 0

  # Rose Pine Moon colors matching ~/.tmux.conf (idle inherits window tab color)
  case "$best" in
    waiting) badge='#[fg=#eb6f92,bold] ?' ;;
    error)   badge='#[fg=#eb6f92,bold] !' ;;
    working) badge='#[fg=#f6c177] ●' ;;
    done)    badge='#[fg=#9ccfd8] ✓' ;;
    idle)    badge=' ○' ;;
    *)       badge='' ;;
  esac

  # Build one batched tmux invocation for pane option + window badge + status refresh.
  set --
  if [ -n "$t_pane" ]; then
    if [ "$eff_state" = "clear" ] || [ -z "$eff_state" ]; then
      set -- "$@" set-option -pqu -t "$t_pane" @agent_pane_state \;
    else
      set -- "$@" set-option -pq -t "$t_pane" @agent_pane_state "$eff_state" \;
    fi
  fi

  if [ -n "$badge" ]; then
    set -- "$@" set-option -wq -t "$win_id" @agent_badge "$badge"
  else
    set -- "$@" set-option -wqu -t "$win_id" @agent_badge
  fi

  for client in $clients; do
    set -- "$@" \; refresh-client -S -t "$client"
  done

  tmux "$@" 2>/dev/null || true
}

case "$cmd" in
  set)
    is_pane_id "$target" || exit 0
    case "$state" in
      working|waiting|done|error|idle) ;;
      *) exit 0 ;;
    esac
    update_window "$target" "$state" "$target"
    ;;
  clear)
    is_pane_id "$target" || exit 0
    update_window "$target" "clear" "$target"
    ;;
  refresh)
    is_win_id "$target" || exit 0
    update_window "" "" "$target"
    ;;
esac

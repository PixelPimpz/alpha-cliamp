#!/usr/bin/env bash
[[ -n "$_ALPHA_CLIAMP_SH" ]] && return 0
_ALPHA_CLIAMP_SH=1

[[ -z "$PLUGIN_ROOT" ]] && PLUGIN_ROOT="$(realpath "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../..")"

ac_init() {
  local session="_cliamp" 
  local w h 
  local sock="cliamp"
  w="${_AC_W:-$(( $(tput cols) / 2 - 4 ))}"; h="${_AC_H:-14}"
  if ! tmux -L "$sock" has-session -t "$session" 2>/dev/null; then
    tmux -L "$sock" -f /dev/null new-session -d -s "$session" -x "$w" -y "$h" "cliamp"
    tmux -L "$sock" set -g window-size latest
    tmux -L "$sock" set -g status off
    tmux -L "$sock" bind -n "${POP_DETACH_KEY:-M-d}" detach-client
  fi
  popped "env -u TMUX tmux -L $sock attach -t $session" "cliamp" "lbox"
}

ac_draw() {
  local unit_w json time_str
  local state artist title station pos icon body
  unit_w="$(( $(tput cols) / 2 -4 ))"
  json="$(cliamp status --json 2>/dev/null)"
  if [[ -z "$json" ]]; then 
    boxer "$BORDERC" "  $(get_icon "music")  cliamp idle  —  [c] launch" "" "$unit_w"
    return 0
  else
    IFS=$'\t' read -r state artist title station pos < <(
      yq_fields ".state" ".track.artist" ".track.title" ".track.station" ".position" <<< "$json" 
    )
    pos="${pos%%.*}"
    pos="${pos:-0}"
    printf -v time_str "%d:%02d" "$(( pos / 60 ))" "$(( pos % 60 ))"
    case "$state" in
      playing) icon="$(get_icon "play")" ;;
      paused)  icon="$(get_icon "pause")" ;;
      *) icon="$(get_icon "stop")" ;;
    esac
    body="${ACCENTC}${icon}  ${TEXTC}${artist:+$artist - }${title}${RESET}"$'\n'
    body+="${MUTEDC}${station:+${station}  }(${time_str})${RESET}"$'\n'
    body+="${MUTEDC}[p] play/pause  [n/b] next/prev  [c] open${RESET}"
    boxer "$BORDERC" "$body" "$(get_icon "music") CLIAMP" "$unit_w"
  fi
}

ac_key() {
  case "$1" in
    p) cliamp toggle >/dev/null 2>&1 ;;
    n) cliamp next   >/dev/null 2>&1 ;;
    b) cliamp prev   >/dev/null 2>&1 ;;
    c) ac_init ;;
    *) return 1 ;;
  esac
}

ac_stop() {
  tmux -L "cliamp" kill-server 2>/dev/null
}

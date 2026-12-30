#!/usr/bin/env bash
[[ -n "$_ALPHA_CLIAMP_SH" ]] && return 0
_ALPHA_CLIAMP_SH=1

[[ -z "$PLUGIN_ROOT" ]] && PLUGIN_ROOT="$(realpath "$(dirname "$(readlink -f "${BASH_SOURCE[0]}")")/../..")"

_AC_VIS_FILE="${XDG_RUNTIME_DIR:-/tmp}/alpha-cliamp-vis-${USER:-u}.json"
_AC_VIS_PID=""
_AC_VIS_LAST_LINE=""
_AC_POLL_STATUS=1
_AC_SPIN_ADVANCE=0
_AC_FLAG_COUNTRY="" _AC_FLAG_VAL=""
_AC_STATE="" _AC_ARTIST="" _AC_TITLE="" _AC_RADIO_NAME="" _AC_RADIO_COUNTRY=""
_AC_POS=0 _AC_DUR=0

declare -ga _AC_BRAILLE=() _AC_PEAK=()
_ac_vis_preload() {
  local -a L=(0x00 0x40 0x44 0x46 0x47)
  local -a R=(0x00 0x80 0xA0 0xB0 0xB8)
  local a b hx ch
  for a in 0 1 2 3 4; do
    for b in 0 1 2 3 4; do
      printf -v hx "%x" "$(( 0x2800 | L[a] | R[b] ))"
      printf -v ch "%b" "\\U${hx}"
      _AC_BRAILLE[a * 5 + b]="$ch"
    done
  done
}
_ac_vis_preload

_ac_vis_start() {
  [[ -n "$_AC_VIS_PID" ]] && kill -0 "$_AC_VIS_PID" 2>/dev/null && return 0
  if [[ -s "${_AC_VIS_FILE}.pid" ]]; then
    local old_pid=""
    IFS= read -r old_pid < "${_AC_VIS_FILE}.pid" 2>/dev/null
    [[ -n "$old_pid" ]] && kill "$old_pid" 2>/dev/null
  fi
  (
    exec >/dev/null 2>&1
    cliamp visstream --fps 25 </dev/null 2>/dev/null | while IFS= read -r _vline; do
      printf '%s\n' "$_vline" > "$_AC_VIS_FILE"
    done
  ) &
  _AC_VIS_PID=$!
  printf '%s\n' "$_AC_VIS_PID" > "${_AC_VIS_FILE}.pid"
}

_ac_vis_stop() {
  if [[ -n "$_AC_VIS_PID" ]]; then
    kill "$_AC_VIS_PID" 2>/dev/null
    _AC_VIS_PID=""
  fi
  if [[ -s "${_AC_VIS_FILE}.pid" ]]; then
    local old_pid=""
    IFS= read -r old_pid < "${_AC_VIS_FILE}.pid" 2>/dev/null
    [[ -n "$old_pid" ]] && kill "$old_pid" 2>/dev/null
  fi
  rm -f "$_AC_VIS_FILE" "${_AC_VIS_FILE}.tmp" "${_AC_VIS_FILE}.pid"
}

ac_tick() {
  local tick="$1" hz="$2"
  (( hz > 0 && tick % hz == 0 )) && _AC_POLL_STATUS=1
  local spin_div=$(( hz >= 6 ? hz / 5 : 1 ))
  (( tick % spin_div == 0 )) && _AC_SPIN_ADVANCE=1
  [[ "$_AC_STATE" == "playing" ]] && return 0
  (( hz > 0 && tick % hz == 0 )) && return 0
  return 1
}

# Render 2-row Unicode Braille spectrum into _AC_VIS_TOP and _AC_VIS_BOT
_ac_vis_render() {
  local cols="${1:-18}"
  _AC_VIS_TOP=""
  _AC_VIS_BOT=""
  [[ -s "$_AC_VIS_FILE" ]] || [[ -n "$_AC_VIS_LAST_LINE" ]] || return 1

  local vline=""
  IFS= read -r vline < "$_AC_VIS_FILE" 2>/dev/null || true
  if [[ "$vline" == *'"bands":['* ]]; then
    _AC_VIS_LAST_LINE="$vline"
  elif [[ -n "$_AC_VIS_LAST_LINE" ]]; then
    vline="$_AC_VIS_LAST_LINE"
  else
    return 1
  fi

  local raw="${vline#*\"bands\":[}"
  raw="${raw%%]*}"
  local -a raw_b=() bands=()
  IFS=',' read -ra raw_b <<< "$raw"
  (( ${#raw_b[@]} == 0 )) && return 1

  local v frac iv pk k=0
  for v in "${raw_b[@]}"; do
    v="${v// /}"
    if [[ "$v" == *e-* || "$v" == *E-* ]]; then
      iv=0
    elif [[ "$v" == 1 || "$v" == 1.* ]]; then
      iv=1000
    elif [[ "$v" == 0.* ]]; then
      frac="${v#0.}000"
      iv=$(( 10#${frac:0:3} ))
    else
      iv=0
    fi
    pk=$(( ${_AC_PEAK[k]:-0} * 992 / 1000 ))
    (( iv > pk )) && pk="$iv"
    (( pk < 120 )) && pk=120
    _AC_PEAK[k]="$pk"
    iv=$(( iv * 1000 / pk ))
    (( iv > 1000 )) && iv=1000
    bands+=("$iv")
    (( k++ ))
  done

  local bcols=$(( cols * 2 )) n=${#bands[@]}
  local -a interp=()
  local c pos idx rem val
  for (( c = 0; c < bcols; c++ )); do
    if (( n <= 1 )); then
      interp+=("${bands[0]}")
    else
      pos=$(( c * (n - 1) * 1000 / (bcols - 1) ))
      idx=$(( pos / 1000 ))
      rem=$(( pos % 1000 ))
      if (( idx >= n - 1 )); then
        interp+=("${bands[n-1]}")
      else
        val=$(( bands[idx] + (bands[idx+1] - bands[idx]) * rem / 1000 ))
        interp+=("$val")
      fi
    fi
  done

  local i fa fb dt_a dt_b db_a db_b
  for (( i = 0; i < bcols; i += 2 )); do
    fa=$(( (interp[i] * 8 + 500) / 1000 ))
    fb=$(( (interp[i+1] * 8 + 500) / 1000 ))
    (( fa > 8 )) && fa=8; (( fa < 0 )) && fa=0
    (( fb > 8 )) && fb=8; (( fb < 0 )) && fb=0
    db_a=$(( fa > 4 ? 4 : fa ))
    db_b=$(( fb > 4 ? 4 : fb ))
    dt_a=$(( fa > 4 ? fa - 4 : 0 ))
    dt_b=$(( fb > 4 ? fb - 4 : 0 ))

    _AC_VIS_TOP+="${_AC_BRAILLE[dt_a * 5 + dt_b]}"
    _AC_VIS_BOT+="${_AC_BRAILLE[db_a * 5 + db_b]}"
  done
}

ac_init() {
  local session="_cliamp" 
  local w h 
  local sock="cliamp"
  w="${_AC_W:-$(( $(tput cols) / 2 - 4 ))}"; h="${_AC_H:-14}"
  if ! tmux -L "$sock" has-session -t "$session" 2>/dev/null; then
    tmux -L "$sock" -f /dev/null new-session -d -s "$session" -x "$w" -y "$h" "cliamp"
    tmux -L "$sock" set -g window-size latest
    tmux -L "$sock" set -g status off
  fi
  tmux -L "$sock" bind -n "${POP_DETACH_KEY:-F4}" detach-client
  popped "env -u TMUX tmux -L $sock attach -t $session" "cliamp" "lbox"
}

ac_draw() {
  local ico_track ico_artist ico_radio
  ico_track="${SUCCESSC}$(get_icon "music" 2>/dev/null)  ${RESET}"
  ico_artist="${SUCCESSC}$(get_icon "user" 2>/dev/null)  ${RESET}"
  ico_radio="${SUCCESSC}$(get_icon "radio" 2>/dev/null)  ${RESET}"
  local unit_w json time_str dur_str hdr_time header
  local state artist title radio_name radio_country pad SPCR plain line1 line2 line3 pos dur icon body
  unit_w="$(( ${LAST_BOX_W:-80} / 2 - 2 ))"
  if (( _AC_POLL_STATUS == 1 )) || [[ -z "$_AC_STATE" ]]; then
    _AC_POLL_STATUS=0
    json="$(cliamp status --json </dev/null 2>/dev/null)"
    if [[ -z "$json" ]]; then
      _AC_STATE=""
      _ac_vis_stop
      declare -F clock_sub >/dev/null && clock_sub "cliamp" "ac_tick" 1
      boxer -r 2 "$BORDERC" "  ${ico_track}  cliamp idle  —  [F4] launch" "" "$unit_w"
      return 0
    fi
    IFS=$'\x1f' read -r _AC_STATE _AC_ARTIST _AC_TITLE _AC_RADIO_NAME _AC_RADIO_COUNTRY _AC_POS _AC_DUR < <(
      yq_fields ".player.state // .state" ".track.artist" ".track.title" '.track.provider_meta["radio.name"] // .track.station' '.track.provider_meta["radio.country"]' ".player.position // .position" ".player.duration // .track.length // .track.duration_secs // .duration_secs // .duration // .track.duration" <<< "$json"
    )
    _AC_POS="${_AC_POS%%.*}"; _AC_POS="${_AC_POS:-0}"
    _AC_DUR="${_AC_DUR%%.*}"; _AC_DUR="${_AC_DUR:-0}"
  fi
  state="$_AC_STATE" artist="$_AC_ARTIST" title="$_AC_TITLE"
  radio_name="$_AC_RADIO_NAME" radio_country="$_AC_RADIO_COUNTRY"
  pos="$_AC_POS" dur="$_AC_DUR"
  if [[ -z "$state" ]]; then
    _ac_vis_stop
    declare -F clock_sub >/dev/null && clock_sub "cliamp" "ac_tick" 1
    boxer -r 2 "$BORDERC" "  ${ico_track}  cliamp idle  —  [c] launch" "" "$unit_w"
    return 0
  else
    if [[ "$state" == "playing" ]]; then
      _ac_vis_start
      declare -F clock_sub >/dev/null && clock_sub "cliamp" "ac_tick" 25
    else
      _ac_vis_stop
      declare -F clock_sub >/dev/null && clock_sub "cliamp" "ac_tick" 1
    fi
    printf -v time_str "%d:%02d" "$(( pos / 60 ))" "$(( pos % 60 ))"
    if [[ "$dur" == *:* ]]; then
      hdr_time="${time_str}/${dur}"
    elif [[ "$dur" =~ ^[0-9]+$ ]] && (( dur > 0 )); then
      printf -v dur_str "%d:%02d" "$(( dur / 60 ))" "$(( dur % 60 ))"
      hdr_time="${time_str}/${dur_str}"
    else
      local -a spin_frames=($'\uee06' $'\uee07' $'\uee08' $'\uee09' $'\uee0a' $'\uee0b')
      local spin="∞"
      if [[ "$state" == "playing" ]]; then
        if (( _AC_SPIN_ADVANCE == 1 )); then
          _AC_SPIN_IDX=$(( (${_AC_SPIN_IDX:-0} + 1) % ${#spin_frames[@]} ))
          _AC_SPIN_ADVANCE=0
        fi
        spin="${spin_frames[$_AC_SPIN_IDX]}"
      fi
      hdr_time="${time_str} ${spin}"
    fi
    case "$state" in
      playing) icon="$(get_icon "play")" ;;
      paused)  icon="$(get_icon "pause")" ;;
      *) icon="$(get_icon "stop")" ;;
    esac
    local footer="[p] play/pause  [n/b] next/prev  [F4] open"
    local hdr_w=$(( unit_w > ${#footer} ? unit_w : ${#footer} ))

    local plain
    title="${title:-Untitled}"
    local max_t=$(( hdr_w - 7 ))
    (( ${#title} > max_t && max_t > 3 )) && title="${title:0:$(( max_t - 1 ))}…"
    plain="$(stripper "${ico_artist}${title}")"
    pad=$(( hdr_w - ${#plain} ))
    (( pad < 1 )) && pad=1
    printf -v SPCR "%*s" "$pad" ""
    line1="${TEXTC}${ico_track}${title}${SPCR}${RESET}"

    artist="${artist:-Unknown}"
    local max_a=$(( hdr_w - 8 ))
    (( ${#artist} > max_a && max_a > 3 )) && artist="${artist:0:$(( max_a - 1 ))}…"
    plain="$(stripper "${ico_artist}${artist}")"
    pad=$(( hdr_w - ${#plain} ))
    (( pad < 1 )) && pad=1
    printf -v SPCR "%*s" "$pad" ""
    line2="${TEXTC}${ico_artist}${artist}${SPCR}${RESET}"

    local radio_flag=""
    if [[ -n "$radio_country" ]]; then
      if [[ "$radio_country" != "$_AC_FLAG_COUNTRY" ]]; then
        _AC_FLAG_COUNTRY="$radio_country"
        _AC_FLAG_VAL="$(get_flag "$radio_country")"
      fi
      radio_flag="$_AC_FLAG_VAL"
    fi

    if [[ -n "$radio_name" ]]; then
      local st_line="${radio_name}${radio_flag:+  $radio_flag}"
      local max_r=$(( hdr_w - 4 ))
      (( ${#st_line} > max_r && max_r > 3 )) && st_line="${st_line:0:$(( max_r - 1 ))}…"
      plain="$(stripper "${ico_radio}${st_line}")"
      pad=$(( hdr_w - ${#plain} ))
      (( pad < 1 )) && pad=1
      printf -v SPCR "%*s" "$pad" ""
      line3="${ico_radio}${MUTEDC}${st_line}${SPCR}${RESET}"$'\n'
    else
      line3=""
    fi

    local mid_text="C L I A M P"
    local left_len=3 right_len=$(( ${#hdr_time} + 2 )) mid_len=${#mid_text}
    local avail=$(( hdr_w - left_len - mid_len - right_len ))

    (( avail < 2 )) && avail=2
    local gap_l=$(( avail / 2 ))
    local gap_r=$(( avail - gap_l ))
    local gl_s gr_s
    printf -v gl_s "%*s" "$gap_l" ""
    printf -v gr_s "%*s" "$gap_r" ""

    local pill_txt_fg pill_play_fg pill_play_bg pill_time_fg pill_time_bg
    pill_txt_fg="$(hex2ansi "${BG_HEX:-#1d2021}")"
    pill_play_fg="${GOLDC:-$ACCENTC}"
    pill_play_bg="${pill_play_fg/38;2;/48;2;}"

    pill_time_fg="${ICONC:-$TAGLINEC}"
    pill_time_bg="${pill_time_fg/38;2;/48;2;}"
    local vis_block="" vis_cols=32
    if [[ "$state" == "playing" ]] && _ac_vis_render "$vis_cols"; then
      vis_block="${GOLDC:-$ACCENTC}${_AC_VIS_TOP}${RESET}"$'\n'"${SUCCESSC}${_AC_VIS_BOT}${RESET}"$'\n\n'
    fi

    body=$'\n'"${vis_block}${line3}${line1}"$'\n'"${line2}"$'\n\n'"${MUTEDC}${footer}${RESET}"
    printf -v header '%b' "${pill_play_fg}\ue0b6${pill_play_bg}${pill_txt_fg}${icon}${RESET}${pill_play_fg}\ue0b4${RESET}${gl_s}${TEXTC}${mid_text}${RESET}${gr_s}${pill_time_fg}\ue0b6${RESET}${pill_time_bg}${pill_txt_fg}${hdr_time}${RESET}${pill_time_fg}\ue0b4${RESET}"
    boxer -r 2 "$BORDERC" "$body" "$header" "$unit_w"
  fi
}

ac_key() {
  case "$1" in
    p) cliamp toggle >/dev/null 2>&1; _AC_POLL_STATUS=1 ;;
    n) cliamp next   >/dev/null 2>&1; _AC_POLL_STATUS=1 ;;
    b) cliamp prev   >/dev/null 2>&1; _AC_POLL_STATUS=1 ;;
    F4) ac_init; _AC_POLL_STATUS=1; return 0 ;;
    *) return 1 ;;
  esac
}

ac_stop() {
  _ac_vis_stop
  declare -F clock_unsub >/dev/null && clock_unsub "cliamp"
  tmux -L "cliamp" kill-server 2>/dev/null
}

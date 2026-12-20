#!/usr/bin/env bash
# Shared UI helpers, manifest parsing, and environment probes for bin/dotfiles and scripts/lib/*.sh.

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  _UI_BOLD=$'\033[1m'
  _UI_DIM=$'\033[2m'
  _UI_RED=$'\033[31m'
  _UI_GREEN=$'\033[32m'
  _UI_YELLOW=$'\033[33m'
  _UI_CYAN=$'\033[36m'
  _UI_RESET=$'\033[0m'
else
  _UI_BOLD=""
  _UI_DIM=""
  _UI_RED=""
  _UI_GREEN=""
  _UI_YELLOW=""
  _UI_CYAN=""
  _UI_RESET=""
fi

case "${LC_ALL:-${LANG:-}}" in
  *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*)
    _UI_RULE="────────────────────────────────────────────────────────────"
    _UI_ARROW="▸"
    _UI_OK="✓"
    _UI_FAIL="✗"
    ;;
  *)
    _UI_RULE="------------------------------------------------------------"
    _UI_ARROW="==>"
    _UI_OK="[ok]"
    _UI_FAIL="[fail]"
    ;;
esac

ui_section() {
  printf '\n%s%s%s\n' "$_UI_DIM" "$_UI_RULE" "$_UI_RESET"
  printf '  %s%s%s%s\n' "$_UI_BOLD" "$_UI_CYAN" "$1" "$_UI_RESET"
  printf '%s%s%s\n' "$_UI_DIM" "$_UI_RULE" "$_UI_RESET"
}

ui_step() {
  printf '\n%s%s%s %s%s%s\n' "$_UI_CYAN" "$_UI_ARROW" "$_UI_RESET" "$_UI_BOLD" "$1" "$_UI_RESET"
}

ui_ok() {
  printf '  %s%s%s %s\n' "$_UI_GREEN" "$_UI_OK" "$_UI_RESET" "$1"
}

ui_info() {
  printf '  %s%s%s\n' "$_UI_DIM" "$1" "$_UI_RESET"
}

ui_warn() {
  printf '  %s[warn]%s %s\n' "$_UI_YELLOW" "$_UI_RESET" "$1"
}

ui_extra() {
  printf '  %s[extra]%s %s\n' "$_UI_YELLOW" "$_UI_RESET" "$1"
}

ui_err() {
  printf '  %s%s%s %s\n' "$_UI_RED" "$_UI_FAIL" "$_UI_RESET" "$1" >&2
}

has_tty() {
  [ -t 0 ] && [ -t 2 ]
}

has_gum() {
  has_tty && command -v gum >/dev/null 2>&1
}

ui_confirm() {
  local prompt="$1"
  local default="${2:-no}"
  if ! has_tty; then
    [ "$default" = "yes" ]
    return
  fi
  if has_gum; then
    if [ "$default" = "yes" ]; then
      gum confirm --default=true "$prompt"
    else
      gum confirm --default=false "$prompt"
    fi
    return
  fi
  local suffix="[y/N]"
  [ "$default" = "yes" ] && suffix="[Y/n]"
  local reply=""
  printf '%s %s ' "$prompt" "$suffix" >&2
  read -r reply || return 1
  case "${reply,,}" in
    y|yes) return 0 ;;
    n|no)  return 1 ;;
    "")    [ "$default" = "yes" ] ;;
    *)     return 1 ;;
  esac
}

# Interactive multi-select returning chosen items on stdout (one per line).
# Usage: ui_choose_multi "Header" item1 item2 ...
ui_choose_multi() {
  local header="$1"
  shift
  [ $# -gt 0 ] || return 0
  if ! has_tty; then
    return 1
  fi
  if has_gum; then
    gum choose --no-limit --header "$header" "$@" || true
    return 0
  fi
  printf '\n%s\n' "$header" >&2
  local i=1 item
  for item in "$@"; do
    printf '  %d) %s\n' "$i" "$item" >&2
    i=$((i + 1))
  done
  printf 'Enter space-separated numbers to select (empty for none): ' >&2
  local selection=""
  read -r selection || return 0
  local idx items=("$@")
  for idx in $selection; do
    if [[ "$idx" =~ ^[0-9]+$ ]] && [ "$idx" -ge 1 ] && [ "$idx" -le "${#items[@]}" ]; then
      printf '%s\n' "${items[$((idx - 1))]}"
    fi
  done
}

# Strip comments and whitespace from a line-oriented manifest file.
read_manifest() {
  local file="$1"
  [ -f "$file" ] || return 0
  while IFS= read -r line || [ -n "$line" ]; do
    line="${line%%#*}"
    line="${line//[[:space:]]/}"
    [ -n "$line" ] && printf '%s\n' "$line"
  done < "$file"
}

profile_active() {
  local needle="$1" p
  for p in "${ACTIVE_PROFILES[@]}"; do
    [ "$p" = "$needle" ] && return 0
  done
  return 1
}

is_gnome_env() {
  case "${XDG_CURRENT_DESKTOP:-}" in
    *GNOME*) return 0 ;;
  esac
  command -v gnome-shell >/dev/null 2>&1
}

has_dbus_session() {
  [ -n "${DBUS_SESSION_BUS_ADDRESS:-}" ]
}

has_desktop_session() {
  [ -n "${DISPLAY:-}${WAYLAND_DISPLAY:-}${XDG_CURRENT_DESKTOP:-}" ]
}

has_systemd() {
  [ -d /run/systemd/system ] && command -v systemctl >/dev/null 2>&1
}

#!/usr/bin/env bash
# Visual section dividers and status helpers for chezmoi lifecycle scripts.

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
  _UI_BOLD=$'\033[1m'
  _UI_DIM=$'\033[2m'
  _UI_CYAN=$'\033[36m'
  _UI_YELLOW=$'\033[33m'
  _UI_RESET=$'\033[0m'
else
  _UI_BOLD=""
  _UI_DIM=""
  _UI_CYAN=""
  _UI_YELLOW=""
  _UI_RESET=""
fi

case "${LC_ALL:-${LANG:-}}" in
  *[Uu][Tt][Ff]-8*|*[Uu][Tt][Ff]8*)
    _UI_RULE="────────────────────────────────────────────────────────────"
    _UI_ARROW="▸"
    ;;
  *)
    _UI_RULE="------------------------------------------------------------"
    _UI_ARROW="==>"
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

ui_warn() {
  printf '\n%s[warn]%s %s\n' "$_UI_YELLOW" "$_UI_RESET" "$1"
}

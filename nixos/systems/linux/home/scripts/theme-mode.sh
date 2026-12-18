set -euo pipefail

gtk_theme_key='/org/gnome/desktop/interface/gtk-theme'
color_scheme_key='/org/gnome/desktop/interface/color-scheme'
light_theme='Orchis-Purple'
dark_theme='Orchis-Purple-Dark'

set_mode() {
  local gtk_theme color_scheme
  case "$1" in
    light)
      gtk_theme=$light_theme
      color_scheme=prefer-light
      ;;
    dark)
      gtk_theme=$dark_theme
      color_scheme=prefer-dark
      ;;
    *)
      printf 'Unknown mode: %s\n' "$1" >&2
      exit 1
      ;;
  esac

  dconf load /org/gnome/desktop/interface/ <<EOF
[/]
gtk-theme='$gtk_theme'
color-scheme='$color_scheme'
EOF

  if [[ -n "${DISPLAY:-}" ]]; then
    systemctl --user try-restart xsettingsd.service || true
  fi

  sync_tmux_palette "$1"
}

current_mode() {
  case "$(dconf read "$color_scheme_key" 2>/dev/null || true)" in
    "'prefer-dark'") printf 'dark\n' ;;
    "'prefer-light'") printf 'light\n' ;;
    *) printf 'unknown\n' ;;
  esac
}

sync_tmux_palette() {
  local palette=$tmux_dark_palette
  local -a tmux_command=(tmux)

  if [[ "$1" == light ]]; then
    palette=$tmux_light_palette
  fi
  if [[ -n "${2:-}" ]]; then
    tmux_command+=(-S "$2")
  fi

  if "${tmux_command[@]}" show-options -s >/dev/null 2>&1; then
    "${tmux_command[@]}" source-file "$palette"
  fi
}

watch_polybar() {
  # dconf emits the key followed by its new value.
  dconf watch "$color_scheme_key" | while IFS= read -r line; do
    if [[ "$line" == "$color_scheme_key" ]]; then
      systemctl --user try-restart polybar.service || continue
    fi
  done
}

case "${1:-toggle}" in
  light|dark)
    set_mode "$1"
    ;;
  toggle)
    if [ "$(current_mode)" = "dark" ]; then
      set_mode light
    else
      set_mode dark
    fi
    ;;
  status)
    printf 'mode=%s\n' "$(current_mode)"
    printf 'gtk-theme=%s\n' "$(dconf read "$gtk_theme_key" 2>/dev/null || printf 'unset')"
    ;;
  current)
    current_mode
    ;;
  watch-polybar)
    watch_polybar
    ;;
  sync-tmux)
    sync_tmux_palette "$(current_mode)" "${2:-}"
    ;;
  *)
    printf 'Usage: theme-mode [light|dark|toggle|status|current|watch-polybar|sync-tmux]\n' >&2
    exit 1
    ;;
esac

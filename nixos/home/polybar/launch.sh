#!/usr/bin/env sh
set -eu

config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/polybar"
if [ "$(theme-mode current)" = light ]; then
  # shellcheck source=colors-light.sh
  . "$config_dir/colors-light.sh"
fi

exec polybar --config="$config_dir/config.ini" mybar

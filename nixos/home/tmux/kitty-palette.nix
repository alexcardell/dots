{ lib, pkgs }:
mode:
let
  lines = lib.splitString "\n" (builtins.readFile (../kitty + "/${mode}-theme.auto.conf"));
  colourSetting =
    line:
    let
      colour = builtins.match "color([0-9]+)[[:space:]]+(#[0-9a-fA-F]{6})[[:space:]]*" line;
    in
    lib.optionalString (colour != null) (
      "set -g pane-colours[${builtins.elemAt colour 0}] '${builtins.elemAt colour 1}'\n"
    );
in
pkgs.writeText "tmux-${mode}-palette.conf" (
  "set -gu pane-colours\n" + lib.concatMapStrings colourSetting lines
)

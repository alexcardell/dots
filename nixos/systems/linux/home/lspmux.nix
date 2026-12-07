{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.services.lspmux;
in
{
  options.services.lspmux.enable = lib.mkEnableOption "the lspmux user service";

  config = lib.mkIf cfg.enable {
    systemd.user.services.lspmux = {
      Unit.Description = "Language server multiplexer";
      Service = {
        ExecStart = "${pkgs.lspmux}/bin/lspmux server";
        Restart = "on-failure";
      };
      Install.WantedBy = [ "default.target" ];
    };
  };
}

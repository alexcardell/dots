{
  writeShellApplication,
  git,
  gh,
  coreutils,
  jq,
  stdenv,
  python3,
  microsandbox,
  guestFlake,
  lib,
}:
writeShellApplication {
  name = "msbx";
  runtimeInputs = [
    git
    gh
    coreutils
    jq
    python3
    microsandbox
  ];
  text =
    (if stdenv.hostPlatform.isDarwin then "harnesses=(copilot)" else "harnesses=(codex pi)")
    + "\n"
    + ''
      sandbox_helper=${./sandbox.py}
      sandbox_config=${./sandbox.yaml}
      guest_flake=${lib.escapeShellArg (toString guestFlake)}
      guest_system=${lib.replaceStrings [ "-darwin" ] [ "-linux" ] stdenv.hostPlatform.system}
    ''
    + builtins.readFile ./agent.sh;
}

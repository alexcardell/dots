{ writeShellApplication, git, coreutils, jq, stdenv, python3, microsandbox }:
writeShellApplication {
  name = "agent";
  runtimeInputs = [ git coreutils jq python3 microsandbox ];
  text = (if stdenv.hostPlatform.isDarwin then "harnesses=(copilot)" else "harnesses=(codex pi)")
    + "\n"
    + ''
    sandbox_helper=${./sandbox.py}
    sandbox_config=${./sandbox.yaml}
  '' + builtins.readFile ./agent.sh;
}

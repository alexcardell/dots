{ writeShellApplication, git, coreutils, jq, stdenv }:
writeShellApplication {
  name = "agent";
  runtimeInputs = [ git coreutils jq ];
  text = (if stdenv.hostPlatform.isDarwin then "harnesses=(copilot)" else "harnesses=(codex pi)")
    + "\n" + builtins.readFile ./agent.sh;
}

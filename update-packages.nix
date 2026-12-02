{
  lib,
  writeShellApplication,
  nix-update,
  additions,
}:
# Runs the `passthru.updateScript` (nix-update-script) of each pkgs/ package
# against this flake.
let
  updatable = lib.filterAttrs (_: p: p.updateScript or null != null) additions;
in
writeShellApplication {
  name = "update-packages";
  runtimeInputs = [ nix-update ];
  text = ''
    rc=0
    ${lib.concatMapAttrsStringSep "\n" (
      # updateScript is [ nix-update ...extraArgs ]; drop the binary name
      name: p:
      "nix-update --flake ${name} ${lib.escapeShellArgs (lib.drop 1 p.updateScript)} \"$@\" || rc=1"
    ) updatable}
    exit "$rc"
  '';
}

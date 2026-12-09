{
  additions,
  pkgs,
  preCommitGen,
}:
let
  inherit (pkgs) lib;
in
{
  inherit (preCommitGen) pre-commit-check;

  # Extract-and-derive logic of the paperless enrichment script, run against
  # the shipped extractor table with fixtures taken from real documents.
  paperless-enrich = pkgs.runCommand "paperless-enrich-self-test" { } ''
    cp ${./hosts/coltrane/paperless/paperless-enrich.py} paperless-enrich.py
    cp ${./hosts/coltrane/paperless/extractors.json} extractors.json
    ${pkgs.python3}/bin/python3 paperless-enrich.py --self-test
    touch $out
  '';

  # The Navidrome plugin under home-manager/noctalia/plugins, checked the way the
  # plugin repositories do it: strict Luau against the plugin API definitions,
  # then the entry scripts against a mocked host. The definitions are pinned to
  # the last official-plugins commit before ui.segmented, which needs plugin_api
  # 60 -- so a control 5.6.0 does not have fails here instead of at runtime.
  noctalia-navidrome-luau =
    pkgs.runCommand "noctalia-navidrome-luau"
      {
        nativeBuildInputs = [
          pkgs.gnugrep
          pkgs.luau-lsp
        ];
        apiDefinitions = pkgs.fetchurl {
          url = "https://raw.githubusercontent.com/noctalia-dev/official-plugins/32bc81d3aa5c5c3c6f0fc329c5e439103a6ab078/noctalia.d.luau";
          hash = "sha256-IhJlcwFZcSKWZkuz50LlRTPGMII0azjcxpM0opBKA2g=";
        };
      }
      ''
        cp -r ${./home-manager/noctalia/plugins/navidrome} plugin
        chmod -R u+w plugin
        cd plugin
        # test/ is a harness, not plugin code.
        if grep -rn -E '^--!(nonstrict|nocheck)' --include='*.luau' --exclude-dir=test .; then
          echo "luau files must stay --!strict" >&2
          exit 1
        fi
        luau-lsp analyze --definitions="$apiDefinitions" panel.luau launcher.luau widget.luau service.luau lib/api.luau
        touch $out
      '';

  noctalia-navidrome-test =
    pkgs.runCommand "noctalia-navidrome-test" { nativeBuildInputs = [ pkgs.luau ]; }
      ''
        cp -r ${./home-manager/noctalia/plugins/navidrome} plugin
        chmod -R u+w plugin
        cd plugin
        ./test/run.sh
        touch $out
      '';
}
// lib.mapAttrs' (name: pkg: lib.nameValuePair "package-${name}" pkg) additions

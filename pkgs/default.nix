# Our packages. Added to pkgs by overlays/additions.nix, exposed as flake
# `packages` and updated by update-packages.nix (via passthru.updateScript).
pkgs: {
  localsend-go = pkgs.callPackage ./localsend-go.nix { };

  # ESP32-C5 ITS-G5 -> MQTT bridge for the duemmel receiver (hosts/duemmel).
  its-g5-bridge = pkgs.callPackage ./its-g5-bridge { };

  # Go (bridgev2) mautrix-telegram, shadows nixpkgs' legacy Python one. Builds
  # against cgo libolm (olm-3.2.16) — only on hosts that permit it (dipper does).
  mautrix-telegram = pkgs.callPackage ./mautrix-telegram.nix { };

  meshtui = pkgs.python3Packages.callPackage ./meshtui/package.nix { };
  meshtui2 = pkgs.python3Packages.callPackage ./meshtui2/package.nix { };
  meshy = pkgs.callPackage ./meshy/package.nix { };
  lilium-voyager = pkgs.callPackage ./lilium-voyager.nix { };
  # Kept although nothing references it since the Commit Mono switch
  # (2026-12-07): it is our build (slashed zero baked in), not a plain
  # nixpkgs pull, so it stays available for a switch back.
  jetbrains-mono-nerd = pkgs.callPackage ./jetbrains-mono-nerd/package.nix { };
  imagingedge4linux = pkgs.callPackage ./imagingedge4linux/package.nix { };
  importsony = pkgs.callPackage ./importsony/package.nix { };
  importsony-jpegs = pkgs.callPackage ./importsony-jpegs/package.nix { };
  paperless-mcp = pkgs.callPackage ./paperless-mcp/package.nix { };
  jadx-headless-mcp = pkgs.callPackage ./jadx-headless-mcp/package.nix { };
  zettelrobbe = pkgs.callPackage ./zettelrobbe/package.nix { };
  calibre-dedrm-plugin = pkgs.callPackage ./calibre-dedrm-plugin/package.nix { };
  calibre-deacsm-plugin = pkgs.callPackage ./calibre-deacsm-plugin/package.nix { };

  # LibreWolf for the MCP automation browser: never publishes
  # navigator.webdriver, so Cloudflare-protected sites are usable from it.
  # Used only as --firefoxPath (hosts/coltrane/coding-agent.nix); the daily
  # browser stays stock (home-manager/modules/librewolf.nix).
  librewolf-automation = pkgs.callPackage ./librewolf-automation.nix { };

  # only nixpkgs-unstable has pkgsCross.wasm32-wasip1 (needed for the wasm build)
  zellij-ssh-tint = pkgs.unstable.callPackage ./zellij-ssh-tint/package.nix { };
}

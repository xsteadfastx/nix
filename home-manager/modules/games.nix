{
  lib,
  nixosConfig,
  pkgs,
  ...
}:
let
  cfg = nixosConfig.features.games;

  gamesLibrary = "$HOME/library/games";

  chdToCue = pkgs.writeShellScriptBin "chd-to-cue" ''
    set -euo pipefail
    base="''${1%.chd}"
    ${pkgs.mame-tools}/bin/chdman extractcd -i "$1" -o "$base.cue" -ob "$base.bin"
  '';

  mednafenBase = "${pkgs.mednafen}/bin/mednafen -sound.device sexyal-literal-default";

  # X11 leftover from the i3 days: xss-lock/xset controlled the X11
  # screensaver, which doesn't exist under sway -- calling xset against
  # XWayland wouldn't touch the session's real lock timeout at all, so that half
  # was already dead weight, not just unported. systemd-inhibit alone still
  # does real work (blocks logind's own idle/sleep action).
  # ponytail: swayidle's timeout isn't suppressed by anything here --
  # gamepad input doesn't count as activity, so a controller-only session can
  # still get screen-locked mid-game. The correct fix is a client that holds
  # a Wayland idle-inhibit-unstable-v1 lock for the game's lifetime; wlinhibit
  # (nixpkgs) looks like the fit but its own README calls it "fundamentally
  # broken" on compositors with correct protocol support, so it's not wired
  # in here. Revisit if this actually bites.
  inhibit = who: cmd: ''
    ${pkgs.systemd}/bin/systemd-inhibit --who="${who}" --why="Gaming" ${cmd}
  '';

  # One entry per system: where to look for a disc, and what to run with it.
  # `dir = null` searches the whole library; `inhibit` wraps the emulator in
  # systemd-inhibit for the ones that hide the pointer and read the gamepad
  # directly.
  systems = {
    n64 = {
      dir = "n64";
      run = "${pkgs.mupen64plus}/bin/mupen64plus --video mupen64plus-video-glide64mk2.so";
    };
    nes = {
      dir = "nes";
      run = mednafenBase;
    };
    gamecube = {
      dir = "gamecube";
      run = "${pkgs.dolphin-emu}/bin/dolphin-emu";
      inhibit = "Dolphin";
    };
    playstation = {
      dir = null;
      find = "-name playstationdisc.cue";
      run = mednafenBase;
    };
    ps2 = {
      dir = "playstation2";
      run = "${pkgs.pcsx2}/bin/pcsx2-qt";
      inhibit = "PCSX2";
    };
  };

  launcher =
    name: s:
    pkgs.writeShellScriptBin name ''
      set -euo pipefail
      rom=$(${pkgs.findutils}/bin/find "${gamesLibrary}${
        lib.optionalString (s.dir != null) "/${s.dir}"
      }" ${s.find or "-type f"} | ${pkgs.fzf}/bin/fzf --preview "${pkgs.eza}/bin/eza -l {}")
      [[ -n "$rom" ]] || exit 0
      ${if s ? inhibit then inhibit s.inhibit "${s.run} \"$rom\"" else "exec ${s.run} \"$rom\""}
    '';

  launchers = lib.mapAttrs launcher systems;
in
lib.mkIf cfg {
  programs.liliumVoyager.enable = true;

  home.packages =
    with pkgs;
    [
      chdToCue
      dolphin-emu
      mednafen
      mupen64plus
      pcsx2
    ]
    ++ builtins.attrValues launchers;
}

{
  lib,
  pkgs,
  nixosConfig,
  ...
}:
let
  cfg = nixosConfig.features;

  # Screen on/off for the idle chain. niri powers DPMS through its own action;
  # under sway this was `swaymsg output * power off`, which is what the old
  # session used to do at the same point in the chain.
  screenPower = state: "${pkgs.niri}/bin/niri msg action power-${state}-monitors";
in
lib.mkIf cfg.desktop {
  # swayidle as a systemd user service (auto-restart).
  services.swayidle = {
    enable = true;
    # Timeouts are seconds of input inactivity. swayidle skips them while a
    # client holds an idle-inhibit (video playback, browser fullscreen), so a
    # running film never blanks the screen out from under you.
    timeouts = [
      {
        timeout = 300;
        command = "${pkgs.swaylock}/bin/swaylock -f";
      }
      {
        # Screen off 5 min after the lock.
        timeout = 600;
        command = screenPower "off";
        resumeCommand = screenPower "on";
      }
    ];
    events = {
      # Lock, then pause whatever is playing. swayidle holds a `delay` sleep
      # inhibitor while it runs this, so logind waits for it -- but "all paused"
      # is still best-effort: MPRIS has no pause-all, this is a per-player loop
      # over the names present at that instant. A player started later misses
      # it, and one reporting CanPause=false (radio streams) only stops.
      # `|| true`: playerctl exits non-zero if any player errors or exits mid-loop.
      # The trailing `sleep 1` is load-bearing: Firefox/LibreWolf answers Pause
      # before it has actually paused (measured 12ms..>1s), and logind freezes the
      # box the moment this returns. Without the beat, the pause can land after
      # the freeze and the stream carries on at wake.
      # ${pkgs.coreutils}/bin/sleep, not `sleep`: swayidle execs this through a
      # bare bash with no coreutils on PATH ("sleep: command not found", seen
      # 2026-12-09 09:06:36), so every binary here needs a store path.
      before-sleep =
        "${pkgs.swaylock}/bin/swaylock -f; "
        + "${pkgs.playerctl}/bin/playerctl --all-players pause || true; "
        + "${pkgs.coreutils}/bin/sleep 1";
      # power-off can survive a suspend/resume; force the outputs back on so a
      # wake doesn't land on a black screen that only lights up on a keypress.
      after-resume = screenPower "on";
    };
  };

  # Plain swaylock, not swaylock-effects (which the old dracula/swaylock theme
  # targeted): that fork is unmaintained (last push 2024-03) and its `screenshot` busy-loops at 100% CPU with several outputs
  # (jirutka/swaylock-effects#46, #67): after an overnight suspend it drew the
  # ring on eDP-1 only, left the externals black and never read the password.
  # Dropped with it: clock/screenshot/blur/vignette/grace/fade-in.
  programs.swaylock = {
    enable = true;
    # Colours come from catppuccin.swaylock (home-manager/modules/catppuccin.nix);
    # only the behaviour flags are ours.
    settings = {
      daemonize = true;
      show-failed-attempts = true;
      font = "CommitMono Nerd Font";
      indicator-idle-visible = true;
      indicator-radius = 100;
      indicator-thickness = 20;
      # Fully transparent separator (8-digit hex, alpha last) -- not a colour.
      separator-color = "00000000";
      ignore-empty-password = true;
    };
  };
}

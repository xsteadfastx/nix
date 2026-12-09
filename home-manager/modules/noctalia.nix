# Noctalia: bar, notification daemon, OSD and launcher in one process. Replaces
# wayle (git history has the bar it drew).
#
# Nix only, no hand-written TOML: `settings` is rendered to
# ~/.config/noctalia/config.toml from the store, and checkConfig runs
# `noctalia config validate` inside the build, so a bad key fails the build
# instead of the login.
#
# ponytail: 5.6 has no switch to turn the settings GUI off, so all four entry
# points are closed instead -- no settings widget in the lanes, no launcher
# footer button, no setup wizard, and middle click unbound bar-wide (it opens
# the clicked widget's settings page by default). `noctalia msg settings-toggle`
# still exists; nothing calls it.
{
  config,
  inputs,
  lib,
  nixosConfig,
  pkgs,
  ...
}:
let
  cfg = nixosConfig.features;

  ctp = import ../../lib/palette.nix {
    inherit lib;
    inherit (config) catppuccin;
  };
  statusbar = import ../lib/statusbar.nix { inherit lib; };
  h = ctp.hex;
  # Subdirectories of the pinned community repo that this desktop actually runs.
  communityPluginDirs = [
    "cat"
    "file-search"
    "niri-displays"
    "nixos-updates"
    "process-manager"
    "syncthing"
    "tailscale"
  ];
  communityPlugins = pkgs.runCommand "noctalia-community-plugins" { } ''
    mkdir -p $out
    ${lib.concatMapStringsSep "\n" (
      dir: "cp -r ${inputs.noctalia-plugins}/${dir} $out/${dir}"
    ) communityPluginDirs}
  '';
  # Same table as the zellij bar: cpu peach, memory sky, disk green, battery
  # pink, clock overlay1.
  seg = name: h statusbar.segments.${name}.color;
in
lib.mkIf cfg.desktop {
  programs.noctalia = {
    enable = true;

    # A unit, not niri's spawn-at-startup: niri-session starts
    # graphical-session.target, which is what this is WantedBy.
    systemd.enable = true;

    # The 16 roles noctalia requires (src/theme/fixed_palette.h:116), filled
    # from the same Catppuccin table everything else uses. No `light` block: it
    # then uses these colours for both modes, and this desktop has no light
    # theme.
    #
    # The `terminal` block is not optional in practice, whatever the docs say:
    # parsePaletteFile() (theme/fixed_palette_json.cpp:197) rejects a palette
    # whose mode has no `terminal` object, and the shell then falls back to the
    # built-in palette with a "custom palette ... not found or invalid" warning.
    # Catppuccin's own terminal mapping, so a template using these looks right.
    customPalettes.Catppuccin = {
      version = 2;
      base = "Catppuccin";
      dark = {
        primary = h "mauve";
        on_primary = h "base";
        secondary = h "blue";
        on_secondary = h "base";
        tertiary = h "teal";
        on_tertiary = h "base";
        error = h "red";
        on_error = h "base";
        surface = h "base";
        on_surface = h "text";
        on_surface_variant = h "subtext0";
        surface_container = h "surface0";
        outline_variant = h "surface1";
        shadow = h "crust";
        hover = h "surface1";
        on_hover = h "text";

        terminal = {
          background = h "base";
          foreground = h "text";
          cursor = h "rosewater";
          cursor_text = h "base";
          selection_bg = h "surface2";
          selection_fg = h "text";
          normal = {
            black = h "surface1";
            red = h "red";
            green = h "green";
            yellow = h "yellow";
            blue = h "blue";
            magenta = h "pink";
            cyan = h "teal";
            white = h "subtext1";
          };
          bright = {
            black = h "surface2";
            red = h "red";
            green = h "green";
            yellow = h "yellow";
            blue = h "blue";
            magenta = h "pink";
            cyan = h "teal";
            white = h "subtext0";
          };
        };
      };
    };

    settings = {
      theme = {
        mode = "dark";
        source = "custom";
        custom_palette = "Catppuccin";
      };

      # Removes weather entirely, not just its requests: the control center
      # drops the tab and its shortcut, and the home tab hides the weather row
      # (control_center_panel.cpp reads cfg.weather.enabled for availability).
      # offline_mode would only have stopped the HTTP call.
      weather.enabled = false;

      # Community plugins, pinned through flake.lock: kind = "path" means the
      # shell reads them straight from the store instead of cloning a git source,
      # and auto_update = "none" keeps it from pulling anything in the background.
      # The built-in catalog is replaced by this list, so the store only shows
      # what is pinned here.
      #
      # The source holds only the plugins enabled below, not the whole repo: the
      # shell parses every manifest it can see, and the rest of the repo contributes
      # nothing but warnings about settings those plugins shadow (and a store list
      # nobody opens -- the settings GUI is disabled). Trimmed at build time, so
      # `nix flake update` still moves everything at once.
      plugins = {
        enabled = [
          "dotnetrob/cat"
          "davemhammer/tailscale"
          "dmopp/nixos-updates"
          "marv/navidrome"
          "nightwatch75/file-search"
          "omerfuyar/process-manager"
          "raycursive/niri-displays"
          "rylos/syncthing"
        ];
        auto_update = "none";
        source = [
          {
            name = "community";
            kind = "path";
            location = "${communityPlugins}";
          }
          # Ours, versioned with this module: home-manager/noctalia/plugins. A
          # source is a directory of plugins plus its catalog.toml -- pointing it
          # at a single plugin directory discovers nothing.
          {
            name = "nix-local";
            kind = "path";
            location = "${../noctalia/plugins}";
          }
        ];
      };

      # `/music` in the launcher and the album panel (Mod+Shift+M). The password
      # is not a setting on purpose: it is read from gopass once per entry.
      plugin_settings."marv/navidrome" = {
        server = "https://sonic.xsfx.name";
        user = "admin";
        password_command = "${pkgs.gopass}/bin/gopass show -o websites/sonic.xsfx.name/admin";
      };

      # Tailscale peers flap constantly (phones going to sleep, DERP reconnects,
      # exit-node switches), and the plugin turns every on/off transition into a
      # notification -- at refresh_interval 10 that is a lot of noise. Poll less,
      # notify never; the panel still lists peers when opened.
      plugin_settings."davemhammer/tailscale" = {
        notify_on_peer_change = false;
        refresh_interval = 30;
      };

      # Reads this repo's flake.lock without touching it: nothing is built, nothing
      # is written, `nix flake update` stays a thing you run yourself. The node name is
      # networking.hostName, so no host name of its own.
      #
      # home_configuration stays unset on purpose: the plugin reads it as a standalone
      # `homeConfigurations.<name>.config`, which this flake does not expose -- home
      # manager runs as a NixOS module here, and the NixOS evaluation already covers its
      # home.packages (scripts/check.sh:167). Setting it only produces an evaluation
      # error in the panel.
      plugin_settings."dmopp/nixos-updates" = {
        flake_dir = "/home/marv/nix";
        nixos_configuration = nixosConfig.networking.hostName;
        check_flatpak = false;
        update_command = "nix flake update";
      };

      # Noctalia draws its own layer-shell wallpaper by default and, with no
      # directory configured, falls back to its bundled noctalia-wallpaper.png on
      # every output -- which is what it painted over the niri background. The
      # wallpaper here is niri's `layout background-color`; noctalia leaves it
      # alone.
      wallpaper.enabled = false;

      # Google Calendar. The account is declarative, the authorization is not:
      # the OAuth consent runs once through `noctalia msg settings-open calendar`
      # -> Accounts -> Add Account -> Google, and the refresh token ends up in
      # Secret Service, never in the store or this repo. After that the GUI copy
      # of this table can be dropped from settings.toml again -- the token is
      # keyed by account id alone (calendar_credential_store.cpp:305).
      calendar = {
        enabled = true;
        account.google = {
          type = "google";
          name = "Google Calendar";
        };
      };

      # Night light follows the sun, and the sun needs a position. Fixed
      # coordinates keep it offline: `auto_locate` would ask
      # api.noctalia.dev/geolocate, and `address` would be geocoded by that same
      # host. The ramp is an hour of wall clock (gamma_service.cpp:24), so a
      # city-level position is plenty of accuracy.
      location = {
        auto_locate = false;
        latitude = 52.4227;
        longitude = 10.7865;
      };

      nightlight = {
        enabled = true;
        temperature_day = 6500;
        temperature_night = 4000;
      };

      shell = {
        # Off because calendar sync is network traffic: `offline_mode` blocks all
        # of it, calendar included. Weather stays gone (weather.enabled above),
        # telemetry and location stay off; what this re-enables is only the rest
        # of the HTTP paths (community palettes/templates, album art).
        offline_mode = false;
        telemetry_enabled = false;
        show_location = false;
        setup_wizard_enabled = false;
        # Nothing else in this session registers a polkit agent.
        polkit_agent = true;
        # Apps started from the launcher otherwise double-fork into this unit's
        # cgroup, so every restart of noctalia -- each switch that touches this
        # file, and every crash -- killed them with it (measured 2026-12-09:
        # LibreWolf's wrapper and its 18 children sat in app.slice/noctalia.service).
        # With this on, `systemd-run` gives each one its own transient service;
        # docs.noctalia.dev/noctalia/compositor-settings/systemd-service says so
        # explicitly, and it needs noctalia under the systemd user manager, which
        # programs.noctalia.systemd.enable already is. `systemd-run` is on the
        # system profile PATH, which is all this unit sees.
        launch_apps_as_systemd_services = true;
        launcher = {
          show_settings_button = false;
          # Set in the GUI once; without this line the app-owned settings.toml
          # keeps overriding the config.
          app_grid = true;
        };
      };

      bar.main = {
        position = "top";
        thickness = 30;
        margin_ends = 0;
        start = [
          "launcher"
          "taskbar"
          "media"
          # Album browser: same lane as the media widget it feeds.
          "navidrome"
        ];
        center = [ ];
        end = [
          "nixos-updates"
          "process-manager"
          "cat"
          "ram"
          "disk"
          "battery"
          "volume"
          "niri-displays"
          "syncthing"
          "tailscale"
          "network"
          "bluetooth"
          "clock"
          "notifications"
          "tray"
        ];
        # Overrides the built-in middle click for every widget on this bar.
        actions.middle = "none";
      };

      # No noctalia widgets for cpu/memory/disk: one sysmon instance each takes
      # the colours the old bar had.
      widget = {
        ram = {
          type = "sysmon";
          stat = "ram_pct";
          color = seg "memory";
        };
        disk = {
          type = "sysmon";
          stat = "disk_used_pct";
          color = seg "disk";
        };
        battery.color = seg "battery";
        clock = {
          color = seg "clock";
          format = "{:%H:%M}";
        };

        # Plugins draw their entry as `<author>/<plugin>:<entry>`.
        # syncthing autodetects URL and API key from ~/.config/syncthing/config.xml,
        # so no secret ends up in the store; tailscale shells out to the CLI.
        # These are the widget's own settings (cat/plugin.toml declares them under
        # [[widget.setting]]), not plugin-level ones.
        # Carries the CPU readout now that the sysmon widget is gone: the number is
        # what the pace is derived from, and the thresholds are lowered so the
        # gait actually reacts on an idle desktop instead of just sitting there.
        cat = {
          type = "dotnetrob/cat:cat";
          cat_size = 28;
          show_cpu_percent = true;
          run_threshold = 40;
          walk_threshold = 5;
        };
        syncthing = {
          type = "rylos/syncthing:bar";
        };
        tailscale = {
          type = "davemhammer/tailscale:status";
        };
        # Icon only: the output resolution is a click away in the panel.
        niri-displays = {
          type = "raycursive/niri-displays:bar";
          show_resolution = false;
        };
        process-manager = {
          type = "omerfuyar/process-manager:widget";
        };
        nixos-updates = {
          type = "dmopp/nixos-updates:updates";
        };
        # Glyph only; the click opens the album panel (bound in the plugin's own
        # [widget.actions], so the bar's middle-click-override does not touch it).
        navidrome = {
          type = "marv/navidrome:bar";
        };

        # App icons per workspace, which is what wayle's niri-workspaces drew.
        # The `workspaces` widget only ever shows index/name -- this is the same
        # data with the window icons, grouped into one capsule per workspace.
        # ponytail: no stretch; item width is content. `taskbar_max_width`
        # (8192 default) is the only width knob, `[widget.*] spacer` with
        # expand = true is how lanes get spread out.
        taskbar = {
          type = "taskbar";
          group_by_workspace = true;
          workspace_group_content = "icons";
          group_single_icon_per_app = true;
          hide_empty_workspaces = true;
          show_workspace_label = false;
        };
      };
    };
  };

  # The tailscale plugin shells out to `tailscale` (system PATH) and `jq`, which
  # nothing else provides: the shell runs as a systemd user unit, so it only sees
  # the profile and system PATHs, not a login shell's. gio is the plugin's optional
  # GUI opener; xdg-open is on the system PATH as its fallback.
  home.packages = [ pkgs.jq ];

  # The app's override file, pinned read-only from the store. Every write goes
  # through resolveAtomicWriteTarget() (config/atomic_file.cpp:48), which follows
  # the symlink into the store and then fails, so the settings GUI cannot persist
  # anything and config.toml stays the only source. The failure is a log warning,
  # not a crash (config_overrides.cpp:2770).
  #
  # This is also what removes the stale login boxes: they only ever existed as
  # overrides in this file.
  #
  # config_version has to follow noctalia's migration counter; a lower number just
  # re-runs a migration it can never write.
  xdg.stateFile."noctalia/settings.toml".source =
    (pkgs.formats.toml { }).generate "noctalia-settings.toml"
      { config_version = 20; };
}

{
  nixosConfig,
  lib,
  pkgs,
  ...
}:
let
  cfg = nixosConfig.features;

  imageMimeTypes = [
    "image/apng"
    "image/avif"
    "image/bmp"
    "image/gif"
    "image/heic"
    "image/jp2"
    "image/jpeg"
    "image/jxl"
    "image/png"
    "image/qoi"
    "image/svg+xml"
    "image/svg+xml-compressed"
    "image/tiff"
    "image/vnd.microsoft.icon"
    "image/webp"
    "image/x-dds"
    "image/x-exr"
    "image/x-portable-anymap"
    "image/x-portable-bitmap"
    "image/x-portable-graymap"
    "image/x-portable-pixmap"
    "image/x-qoi"
    "image/x-tga"
    "image/x-win-bitmap"
    "image/x-xbitmap"
    "image/x-xpixmap"
  ];
  # Calibre claims the OOXML document types on install; these win over it.
  # Each type must name the component that actually declares it in its MimeType
  # line -- startcenter declares none of them, so pointing the defaults there
  # (or at a name that does not exist) silently falls back to Calibre again.
  officeApplication = {
    "application/msword" = "writer";
    "application/rtf" = "writer";
    "application/vnd.oasis.opendocument.text" = "writer";
    "application/vnd.openxmlformats-officedocument.wordprocessingml.document" = "writer";
    "application/vnd.ms-excel" = "calc";
    "application/vnd.oasis.opendocument.spreadsheet" = "calc";
    "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet" = "calc";
    "application/vnd.ms-powerpoint" = "impress";
    "application/vnd.oasis.opendocument.presentation" = "impress";
    "application/vnd.openxmlformats-officedocument.presentationml.presentation" = "impress";
  };
in
{
  imports = [
    # ./chromium.nix
    ./librewolf.nix
    ./fonts
    ./ghostty.nix
    ./gtk
    ./niri
    ./lock.nix
  ];

  # Desktop tools that used to live in the sway module: the output-arrangement
  # GUI and the screenshot chain (grim/slurp -> satty -> wl-copy, native Wayland
  # end to end). The tray applet is gone: noctalia's syncthing plugin is the front
  # end now, and there is no tray icon left for it to host.
  home.packages = lib.mkIf cfg.desktop [
    pkgs.libnotify # notify-send, for aerc's mail-received hook
    pkgs.wdisplays
    pkgs.grim
    pkgs.slurp
    pkgs.satty
    pkgs.wl-clipboard
    pkgs.handbrake
    # pkgs.unstable.makemkv
    pkgs.unstable.evince
    pkgs.unstable.gimp
    pkgs.unstable.libmediainfo
    pkgs.libreoffice
    pkgs.unstable.loupe
    pkgs.unstable.mediaelch
    pkgs.unstable.mpv
    pkgs.unstable.mqttx
    pkgs.unstable.newsflash
    pkgs.unstable.peek # gif screen recorder
    pkgs.unstable.rawtherapee
    pkgs.unstable.remmina
    pkgs.rustdesk-flutter
    pkgs.unstable.signal-desktop
    pkgs.unstable.simple-scan
    pkgs.unstable.system-config-printer
    pkgs.unstable.thunar
    pkgs.unstable.tor-browser
    pkgs.unstable.xdotool
  ];

  home.sessionVariables = {
    DEFAULT_BROWSER = "librewolf";
  };

  # The Navidrome plugin drives mpv through MPRIS (transport buttons and the
  # shell's media widget come from the same interface), so mpv needs the bridge.
  # mpv only scans its own scripts dirs, and programs.mpv is not used here (the
  # package is unstable, mpv.conf is hand-written), so the one .so is linked in.
  xdg.configFile."mpv/scripts/mpris.so".source =
    "${pkgs.mpvScripts.mpris}/share/mpv/scripts/mpris.so";

  # Detailed list instead of icons for every folder that has no view of its own.
  # Thunar reads the xfconf key "thunar"/"default-view" on each new window and
  # copies it into "last-view"; the GType name is the whole value. The key is
  # rewritten on every switch, so changing it in the GUI only lasts until the
  # next rebuild -- that is the point of setting it here.
  xfconf = lib.mkIf cfg.desktop {
    settings.thunar."default-view" = "ThunarDetailsView";
  };

  xdg.mimeApps.enable = true;
  xdg.mimeApps.defaultApplications = lib.mkIf cfg.desktop (
    {
      "x-scheme-handler/http" = [ "librewolf.desktop" ];
      "x-scheme-handler/https" = [ "librewolf.desktop" ];
      "inode/directory" = [ "thunar.desktop" ];
      # Calibre claims this on install; PDFs are documents first, ebooks second.
      "application/pdf" = [ "org.gnome.Evince.desktop" ];
    }
    // lib.genAttrs imageMimeTypes (_: [ "org.gnome.Loupe.desktop" ])
    // lib.mapAttrs (_: app: [ "${app}.desktop" ]) officeApplication
  );
}

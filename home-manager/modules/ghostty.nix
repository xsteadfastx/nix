{
  pkgs,
  lib,
  nixosConfig,
  ...
}:
let
  cfg = nixosConfig.features;
in
lib.mkIf cfg.desktop {
  # `programs.ghostty.settings` instead of a hand-written config file: the theme
  # is then owned by catppuccin.ghostty (home-manager/modules/catppuccin.nix), which installs
  # the theme file and sets `theme = "light:<f>,dark:<f>"` -- no flavour string
  # here, and no second writer for ~/.config/ghostty/config.
  #
  # The package is pinned here rather than added to home.packages: the module
  # installs its own `package`, and two ghostty builds in the profile collide on
  # share/bat/syntaxes/ghostty.sublime-syntax.
  programs.ghostty = {
    enable = true;
    package = pkgs.unstable.ghostty;
    settings = {
      font-family = "FiraCode Nerd Font";
      # No font-feature: Fira Code's ligatures (== != -> => <= >= :: ||) come from
      # `calt`, on by default, and keep the cell count. No font-style: Light,
      # Regular, Medium, SemiBold, Bold and Retina are all installed, so switch
      # this if Regular reads too thin.
      # 15pt = 20px here, a whole-pixel em on the ~92 DPI externals (ghostty is
      # grayscale-only).
      font-size = 13;
      # No freetype-load-flags: ghostty's defaults (hinting, light target) are
      # what we want, and they measured sharper than the unhinted rendering
      # (0.379 vs 0.359 fully-snapped ink pixels at 20px).
      shell-integration = "fish";
      # ghostty 1.4 reworked copy-on-select (ghostty#12600): the Linux default
      # `primary` fills only the PRIMARY selection, so selecting text no longer
      # lands on the CLIPBOARD that Ctrl+Shift+V pastes from. `both` restores
      # the 1.3 behavior: mark + select copies to PRIMARY *and* CLIPBOARD.
      copy-on-select = "both";
      window-decoration = false;
      gtk-single-instance = true;
      mouse-hide-while-typing = true;
      app-notifications = "no-clipboard-copy";
      bell-features = "true";
      desktop-notifications = true;
    };
  };
}

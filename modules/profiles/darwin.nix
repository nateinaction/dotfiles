{
  imports = [
    ../default.nix
    ../darwin.nix
    ../firefox.nix
    ../chromium.nix
  ];

  dotfiles = {
    gui.enable = true;
    firefox.enable = true;
    chromium.enable = true;
  };
}

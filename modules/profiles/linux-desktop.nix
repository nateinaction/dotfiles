{
  imports = [
    ../default.nix
    ../linux.nix
    ../cosmic.nix
    ../firefox.nix
    ../chromium.nix
  ];

  dotfiles = {
    gui.enable = true;
    linux.desktop.enable = true;
    cosmic.enable = true;
    firefox.enable = true;
    chromium.enable = true;
  };
}

{
  imports = [
    ../default.nix
    ../linux.nix
    ../kde.nix
    ../firefox.nix
  ];

  dotfiles = {
    gui.enable = true;
    linux.desktop.enable = true;
    kde.enable = true;
    firefox.enable = true;
  };
}

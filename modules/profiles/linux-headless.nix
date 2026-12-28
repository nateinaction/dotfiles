{
  imports = [
    ../default.nix
    ../linux.nix
  ];

  dotfiles = {
    gui.enable = false;
    linux.desktop.enable = false;
  };
}

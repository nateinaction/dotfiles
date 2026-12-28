{
  imports = [
    ../default.nix
    ../darwin.nix
    ../firefox.nix
  ];

  dotfiles = {
    gui.enable = true;
    firefox.enable = true;
  };
}

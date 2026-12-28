{
  imports = [
    ../default.nix
    ../linux.nix
    ../cosmic.nix
    ../firefox.nix
  ];

  dotfiles = {
    gui.enable = true;
    linux.desktop.enable = true;
    cosmic.enable = true;
    firefox.enable = true;
  };
}

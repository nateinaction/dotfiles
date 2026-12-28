{
  imports = [
    ./darwin.nix
  ];

  # Reference work profile with safe empty defaults; real employer values live
  # in a private dotfiles-work wrapper flake importing this repository.
  dotfiles.work.enable = true;
}

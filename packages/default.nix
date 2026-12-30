{
  pkgs,
}:
let
  # OpenCode v2 is not in nixpkgs (which carries 1.x). Package the
  # official standalone CLI binary instead, pinned by version and hash.
  # Available builds/hashes:
  #   https://opencode.ai/update/api/latest/cli/opencode
  opencode-v2 = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
    pname = "opencode";
    version = "2.2.0";

    src = pkgs.fetchurl (
      if pkgs.stdenv.hostPlatform.isDarwin then
        {
          url = "https://opencode.ai/files/bin/${finalAttrs.version}/opencode-darwin-${
            if pkgs.stdenv.hostPlatform.isAarch64 then "arm64" else "x64"
          }.zip";
          hash =
            if pkgs.stdenv.hostPlatform.isAarch64 then
              "sha256-xxsc2WVBU5rTjip1N30vQ9KidWcomhQ3GhgumggA2z0="
            else
              "sha256-zBkaHOybnNAZLXjcBmu/SHMGORMUIvpUyHxIWoIbodU=";
        }
      else
        {
          url = "https://opencode.ai/files/bin/${finalAttrs.version}/opencode-linux-${
            if pkgs.stdenv.hostPlatform.isAarch64 then "arm64" else "x64"
          }.tar.gz";
          hash =
            if pkgs.stdenv.hostPlatform.isAarch64 then
              "sha256-Hxzg/Ae5JFqBX/qdZS27gOaw8H5b906ofSscAzn7rFI="
            else
              "sha256-bVl5cKjMRI8bmp9kVTJYSzOd06uVg7tfBj8T2D5Udo8=";
        }
    );

    nativeBuildInputs =
      pkgs.lib.optionals pkgs.stdenv.hostPlatform.isDarwin [ pkgs.unzip ]
      ++ pkgs.lib.optionals (!pkgs.stdenv.hostPlatform.isDarwin) [ pkgs.autoPatchelfHook ];

    buildInputs = pkgs.lib.optionals (!pkgs.stdenv.hostPlatform.isDarwin) [
      pkgs.stdenv.cc.cc.lib
      pkgs.zlib
    ];

    dontConfigure = true;
    dontBuild = true;

    sourceRoot = ".";
    unpackPhase = ''
      runHook preUnpack
      unpackFile $src
      runHook postUnpack
    '';

    installPhase = ''
      runHook preInstall
      install -Dm755 "$(find . -type f -name opencode -print -quit)" $out/bin/opencode
      runHook postInstall
    '';

    meta = {
      description = "OpenCode v2 terminal AI coding agent (standalone binary)";
      homepage = "https://opencode.ai";
      license = pkgs.lib.licenses.mit;
      mainProgram = "opencode";
      platforms = [
        "aarch64-darwin"
        "x86_64-linux"
        "aarch64-linux"
      ];
    };
  });

  # Grok Build CLI (xAI) is not in nixpkgs. Package the official
  # standalone binary, pinned by version and hash.
  grok-build = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
    pname = "grok";
    version = "1.0.116";

    src = pkgs.fetchurl (
      let
        platform =
          if pkgs.stdenv.hostPlatform.isDarwin then
            "macos-aarch64"
          else if pkgs.stdenv.hostPlatform.isAarch64 then
            "linux-aarch64"
          else
            "linux-x86_64";
      in
      {
        url = "https://x.ai/cli/grok-${finalAttrs.version}-${platform}";
        hash =
          {
            macos-aarch64 = "sha256-+aYbsoDU+ZlQVZhv8x1/gC/Uh31l/UCC4SqYyH1uCA8=";
            linux-x86_64 = "sha256-lrfUNtdAXri02lrV/Z+XyQC41jF1aCqkHbEZpewcKcA=";
            linux-aarch64 = "sha256-psotDZNXm08DUDfnkeDCB5kppMkFzmGm/gN86CY28Hw=";
          }
          .${platform};
      }
    );

    nativeBuildInputs = pkgs.lib.optionals (!pkgs.stdenv.hostPlatform.isDarwin) [
      pkgs.autoPatchelfHook
    ];
    buildInputs = pkgs.lib.optionals (!pkgs.stdenv.hostPlatform.isDarwin) [
      pkgs.stdenv.cc.cc.lib
    ];

    dontUnpack = true;
    dontConfigure = true;
    dontBuild = true;
    dontFixup = pkgs.stdenv.hostPlatform.isDarwin;

    installPhase = ''
      runHook preInstall
      install -Dm755 $src $out/bin/grok
      runHook postInstall
    '';

    meta = {
      description = "Grok Build, xAI's terminal coding agent (standalone binary)";
      homepage = "https://x.ai/cli";
      license = pkgs.lib.licenses.unfree;
      mainProgram = "grok";
      platforms = [
        "aarch64-darwin"
        "x86_64-linux"
        "aarch64-linux"
      ];
    };
  });

  # nixpkgs builds Ollama without the MLX runtime on macOS. Package the
  # official Darwin release pinned by version and hash.
  ollama-mlx = pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
    pname = "ollama";
    version = "0.40.18";

    src = pkgs.fetchurl {
      url = "https://github.com/ollama/ollama/releases/download/v${finalAttrs.version}/ollama-darwin.tgz";
      hash = "sha256-AVJh9DTTHX8Hgfi6a1nMjh9w7LVipObbRN/dXgL35WI=";
    };

    sourceRoot = ".";
    dontConfigure = true;
    dontBuild = true;
    dontFixup = true;

    installPhase = ''
      runHook preInstall
      install -d $out/lib/ollama $out/bin
      cp -R . $out/lib/ollama
      ln -s $out/lib/ollama/ollama $out/bin/ollama
      runHook postInstall
    '';

    meta = {
      description = "Ollama official macOS release, bundling the MLX runtime";
      homepage = "https://ollama.com";
      license = pkgs.lib.licenses.mit;
      mainProgram = "ollama";
      platforms = [ "aarch64-darwin" ];
    };
  });

  # nixpkgs only builds Chromium for Linux. Package the official upstream
  # Chromium Mac_Arm snapshot pinned by revision and hash.
  # Latest revision:
  #   https://commondatastorage.googleapis.com/chromium-browser-snapshots/Mac_Arm/LAST_CHANGE
  chromium-darwin =
    let
      revision = "1784207";
    in
    pkgs.stdenvNoCC.mkDerivation {
      pname = "chromium";
      version = "162.0.8249.0-r${revision}";

      src = pkgs.fetchurl {
        url = "https://commondatastorage.googleapis.com/chromium-browser-snapshots/Mac_Arm/${revision}/chrome-mac.zip";
        hash = "sha256-iNTZLCNQUA9tpmpP6XtgcChkHZn0p4aV4v2fEuSr+8Q=";
      };

      nativeBuildInputs = [ pkgs.unzip ];

      sourceRoot = ".";
      dontConfigure = true;
      dontBuild = true;
      dontFixup = true;

      unpackPhase = ''
        runHook preUnpack
        unpackFile $src
        runHook postUnpack
      '';

      installPhase = ''
        runHook preInstall
        mkdir -p $out/Applications $out/bin
        cp -a chrome-mac/Chromium.app $out/Applications/Chromium.app
        cat > $out/bin/chromium <<EOF
        #!/bin/sh
        exec "$out/Applications/Chromium.app/Contents/MacOS/Chromium" "\$@"
        EOF
        chmod +x $out/bin/chromium
        runHook postInstall
      '';

      meta = {
        description = "Open-source web browser from Google (official macOS ARM64 snapshot)";
        homepage = "https://www.chromium.org/";
        license = pkgs.lib.licenses.bsd3;
        mainProgram = "chromium";
        platforms = [ "aarch64-darwin" ];
      };
    };
in
{
  inherit opencode-v2 grok-build;
}
// pkgs.lib.optionalAttrs pkgs.stdenv.hostPlatform.isDarwin {
  inherit chromium-darwin ollama-mlx;
}

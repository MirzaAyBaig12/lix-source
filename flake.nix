{
  description = "Known-good, already-cached Lix lock (main only moves after the cache has the build)";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    # Lix `main`. `flake = false` because it is a plain source tree, not a flake;
    # lix-module's overlay builds it from `lix + "/package.nix"`.
    lix = {
      url = "https://git.lix.systems/lix-project/lix/archive/refs/heads/main.tar.gz";
      flake = false;
    };

    lix-module = {
      url = "https://git.lix.systems/lix-project/nixos-module/archive/main.tar.gz";
      inputs.lix.follows = "lix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      lix,
      lix-module,
      ...
    }:
    let
      inherit (nixpkgs) lib;

      system = "x86_64-linux";
      # lix-module builds Lix with its own nixpkgs' clangStdenv, so keeping a single
      # nixpkgs for everything here is what makes the store paths reproducible.
      packages = lix-module.packages.${system};

      # lix-module's overlay traces a warning whenever the major version of the Lix
      # it builds does not match the version recorded in its `version.json` (still
      # 2.96 while we deliberately track `main`, 2.97-dev). There is no option to
      # turn that off, so rebuild the exact same package in an overlay that runs
      # after the module's: the module's traced `lix` attribute is then never
      # forced. Keep this in sync with lix-module's overlay.nix.
      lixVersion = builtins.fromJSON (builtins.readFile (lix + "/version.json"));
      versionSuffix = lib.optionalString (!lixVersion.official_release)
        "-pre${
          builtins.substring 0 8 (lix.lastModifiedDate or lix.lastModified or "19700101")
        }-dev_${lix.shortRev or lix.dirtyShortRev or "dirty"}";
      noVersionWarning =
        final: _prev:
        {
          lix = final.callPackage (lix + "/package.nix") {
            inherit versionSuffix;
            stdenv = final.clangStdenv;
          };
        };
    in
    {
      packages.${system} = {
        lix = packages.default; # pkgs.nix = Lix
        inherit (packages) nix-eval-jobs nix-doc;
        default = self.packages.${system}.lix;
      };

      # Import the upstream module, then apply `noVersionWarning` after its overlay
      # (`mkAfter`), so `pkgs.lix` is the untraced copy of the same derivation.
      nixosModules.default =
        { lib, ... }:
        {
          imports = [ lix-module.nixosModules.default ];
          nixpkgs.overlays = lib.mkAfter [ noVersionWarning ];
        };

      # Same thing for consumers that apply the overlay directly.
      overlays.default = lib.composeManyExtensions [
        lix-module.overlays.default
        noVersionWarning
      ];
    };
}

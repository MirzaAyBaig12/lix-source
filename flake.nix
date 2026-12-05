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
      # Everything CI builds and caches comes from THE SAME overlay a consumer applies
      # (`overlays.default` below). Never take packages from `lix-module.packages`: that
      # is a second code path which can silently diverge from what the module ships, and
      # then CI caches derivations nobody evaluates. Keeping a single nixpkgs for
      # everything is also what makes the store paths reproducible.
      pkgs = import nixpkgs {
        inherit system;
        overlays = [ self.overlays.default ];
      };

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
        lix = pkgs.lix;
        nix-eval-jobs = pkgs.nix-eval-jobs;
        nix-doc = pkgs.nix-doc;
        default = pkgs.lix;
      };

      # A minimal NixOS system that uses the module exactly like a consumer's config does.
      # CI dry-runs it to prove that a real system using this lock does not have to build
      # Lix (see the "Consumer simulation" step). Never deployed.
      nixosConfigurations.consumer = lib.nixosSystem {
        inherit system;
        modules = [
          self.nixosModules.default
          {
            boot.loader.grub.enable = false;
            fileSystems."/" = {
              device = "none";
              fsType = "tmpfs";
            };
            system.stateVersion = "26.05";
          }
        ];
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

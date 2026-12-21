{
  description = "Known-good, already-cached Lix lock (main only moves after the cache has the build)";

  # Inputs are pinned with tack (.tack/pins.toml).
  outputs =
    { self, ... }@args:
    let
      inputs = (import ./.tack) { overrides = args.tackOverrides or { }; };
      inherit (inputs) nixpkgs lix;
      inherit (nixpkgs) lib;

      system = "x86_64-linux";
      # Everything CI builds and caches comes from THE SAME overlay a consumer applies
      # (`overlays.default` below). Keeping a single nixpkgs for everything is what
      # makes the store paths reproducible.
      pkgs = import nixpkgs {
        inherit system;
        overlays = [ self.overlays.default ];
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

      # The separate lix-module flake was folded into Lix itself.
      nixosModules.default = lix.nixosModules.default;
      overlays.default = lix.overlays.default;
    };
}

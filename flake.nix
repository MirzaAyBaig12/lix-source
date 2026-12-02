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
    { self, nixpkgs, lix-module, ... }:
    let
      system = "x86_64-linux";
      # lix-module builds Lix with its own nixpkgs' clangStdenv, so keeping a single
      # nixpkgs for everything here is what makes the store paths reproducible.
      packages = lix-module.packages.${system};
    in
    {
      packages.${system} = {
        lix = packages.default; # pkgs.nix = Lix
        inherit (packages) nix-eval-jobs nix-doc;
        default = self.packages.${system}.lix;
      };

      nixosModules.default = lix-module.nixosModules.default;
      overlays.default = lix-module.overlays.default;
    };
}

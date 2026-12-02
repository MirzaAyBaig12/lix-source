# lix-source

A tiny flake whose `main` branch is a **known-good, already-cached** lock for Lix.

The idea: `main` only moves **after** the build for that exact lock is in
[cachix.org](https://lix.cachix.org). A daily GitHub Actions job bumps `flake.lock`
in the runner only, builds Lix from lix `main` (plus `nix-eval-jobs`), pushes them to
the `lix` Cachix cache, checks that every store path is really downloadable, and only
then commits `flake.lock` to `main`. If any step fails, nothing is committed, so a pin
to this repo never causes a source build. When the cache already has the paths for the
new lock (evaluation-only check), it skips the build and push and just commits the lock.

## Inputs

- `nixpkgs` = `nixos-unstable`
- `lix` = Lix `main` (the `main` tarball, `flake = false`)
- `lix-module` = the Lix NixOS module, with `lix` and `nixpkgs` following the inputs
  above so everything is built against one nixpkgs (this is what keeps the store
  paths stable).

## Outputs

- `packages.x86_64-linux.{lix, nix-eval-jobs, nix-doc}`
- `packages.x86_64-linux.default` = `lix`
- `nixosModules.default`, `overlays.default` (re-exported from `lix-module`)

## Schedule

`.github/workflows/update-and-cache.yml` runs daily at `06:03 America/Vancouver`
(`cron: "3 6 * * *"` with `timezone: "America/Vancouver"`, so DST is handled).

**The repo has no `flake.lock` until the first successful run.** The first scheduled
run (or a manual `workflow_dispatch`) creates it, and it is only committed once the
build, the Cachix push and the cache verification all pass. You can also run it
manually with `force: true` to commit the lock even when `nix flake update` changed
nothing.

It needs the repository secret `CACHIX_AUTH_TOKEN`, a token with **push** rights to
the `lix` cache on Cachix; without them the run fails before building anything.

## Using it from nix-config

Because the cached derivation is built against *this* flake's nixpkgs, `nix-config`
has to use the same nixpkgs or the store paths won't match. The easiest way is to
make `nixpkgs` follow this flake:

```nix
{
  inputs = {
    lix-source.url = "github:MirzaAyBaig12/lix-source";
    nixpkgs.follows = "lix-source/nixpkgs";
  };

  outputs = { nixpkgs, lix-source, ... }: {
    nixosConfigurations.host = nixpkgs.lib.nixosSystem {
      modules = [
        lix-source.nixosModules.default
        { nixpkgs.overlays = [ lix-source.overlays.default ]; }
      ];
    };
  };
}
```

(Or skip the overlay/module and use `lix-source.packages.x86_64-linux.lix`
directly, which is already the evaluated package for the cached nixpkgs.)

Since `main` only contains locks whose outputs are confirmed present in
`https://lix.cachix.org`, `nh os switch` downloads Lix instead of compiling it for
~40 minutes. Add the cache as a substituter:

```nix
nix.settings = {
  extra-substituters = [ "https://lix.cachix.org" ];
  extra-trusted-public-keys = [
    "lix.cachix.org-1:Pnz9vvW0pvlTmUAFmvlx3LHseovdCUMf81z69y6AYAw="
  ];
};
```

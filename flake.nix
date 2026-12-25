{
  description = "bloodtest: runs only the tests a change can reach, in eight languages";

  # The same rev as scoot, so that both shells share one store.
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/78cc855faf4382e44b781c23bf9f456b924ef0e2";

  outputs =
    { nixpkgs, ... }:
    let
      systems = [
        "aarch64-linux"
        "x86_64-linux"
        "aarch64-darwin"
      ];
      forEach = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
    in
    {
      devShells = forEach (pkgs: {
        default = pkgs.mkShell {
          nativeBuildInputs = [
            # Taken from scoot (nix/blood.nix there); its scripts/update-blood
            # knows how to move the pin.
            (pkgs.callPackage ./nix/blood.nix { })
            pkgs.git
            # What the end-to-end check runs: one test tool for each language.
            pkgs.nodejs
            (pkgs.python3.withPackages (p: [ p.pytest ]))
            pkgs.dotnet-sdk_10
            pkgs.go
            pkgs.cargo
            pkgs.rustc
            pkgs.lean4
            pkgs.tlaplus
          ];
          DOTNET_CLI_TELEMETRY_OPTOUT = "1";
          DOTNET_NOLOGO = "1";
          shellHook = ''
            export TMPDIR=/tmp
            blood cache prune --max-gb 1 > /dev/null 2>&1 || true
          '';
        };
      });
    };
}

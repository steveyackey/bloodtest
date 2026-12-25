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
      # One toolchain for the shell and the package.
      build = pkgs: rec {
        blood = pkgs.callPackage ./nix/blood.nix { };
        bloodtest = pkgs.callPackage ./nix/bloodtest.nix { inherit blood; };
      };
    in
    {
      packages = forEach (
        pkgs:
        let
          all = build pkgs;
        in
        all // { default = all.bloodtest; }
      );

      # `nix flake check`: what needs no network. test/ has the rest.
      checks = forEach (
        pkgs:
        let
          inherit (build pkgs) blood bloodtest;
          script =
            name: tools:
            pkgs.runCommand "bloodtest-${name}"
              {
                nativeBuildInputs = [
                  pkgs.bash
                  pkgs.git
                  pkgs.procps
                ]
                ++ tools;
                BLOODTEST = pkgs.lib.getExe bloodtest;
              }
              ''
                export HOME=$TMPDIR
                bash ${./test}/${name}.sh | tee $out
              '';
        in
        {
          worktrees = script "worktrees" [ pkgs.nodejs ];
          ci = script "ci" [ pkgs.go ];
          grow = script "grow" [ ];
          blood = script "blood" [
            blood
            pkgs.clang
            pkgs.python3
          ];
        }
      );

      # For the dev shell of another repository: pkgs.bloodtest.
      overlays.default = final: _: { inherit (build final) bloodtest; };

      devShells = forEach (pkgs: {
        default = pkgs.mkShell {
          nativeBuildInputs = [
            # Taken from scoot (nix/blood.nix there); its scripts/update-blood
            # knows how to move the pin.
            (build pkgs).blood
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

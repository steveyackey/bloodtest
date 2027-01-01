{
  description = "bloodtest: runs only the tests a change can reach, in eight languages";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/78cc855faf4382e44b781c23bf9f456b924ef0e2";

  # The Blood compiler, by blood-nix's commit: what it mends between two releases of Blood has no tag.
  # With another Blood, package.lock, the hash in nix/bloodtest.nix and .github/workflows/windows.yml move too.
  inputs.blood-nix = {
    url = "github:steveyackey/blood-nix/c835aec6768852f281dde5bf1c963b04c26b1f81";
    inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    { nixpkgs, blood-nix, ... }:
    let
      systems = [
        "aarch64-linux"
        "x86_64-linux"
        "aarch64-darwin"
      ];
      forEach = f: nixpkgs.lib.genAttrs systems (system: f nixpkgs.legacyPackages.${system});
      # One toolchain for the shell and the package.
      build = pkgs: rec {
        blood = blood-nix.packages.${pkgs.stdenv.hostPlatform.system}.default;
        bloodtest = pkgs.callPackage ./nix/bloodtest.nix {
          inherit blood;
          bloodLib = blood-nix.lib.${pkgs.stdenv.hostPlatform.system};
        };
      };
    in
    {
      packages = forEach (
        pkgs:
        let
          all = build pkgs;
        in
        all
        // {
          default = all.bloodtest;
          archive = all.bloodtest.archive;
        }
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
          # What a release hands out.
          inherit (bloodtest) archive;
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
            (build pkgs).blood
            pkgs.git
            # Writes the changelog.
            pkgs.git-cliff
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
            # The check of commit messages; for this repository only.
            if [ "$(git rev-parse --show-toplevel 2> /dev/null)" = "$PWD" ] && [ -d .githooks ]; then git config core.hooksPath .githooks; fi
            blood cache prune --max-gb 1 > /dev/null 2>&1 || true
          '';
        };
      });
    };
}

# bloodtest itself. A build has no network, so Blood's own packages are fetched before it, by Blood,
# which also checks them against package.lock.
{
  lib,
  stdenv,
  cacert,
  makeWrapper,
  runCommand,
  git,
  musl,
  blood,
}:
let
  # The program says it too, so it stands there only.
  version = builtins.head (
    builtins.match ".*const VERSION: str = \"([^\"]*)\".*" (builtins.readFile ../src/update.blood)
  );
  locked = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../package.blood
      ../package.lock
    ];
  };
  # After a change to package.lock: put lib.fakeHash here, build, and copy the hash it names.
  packages = stdenv.mkDerivation {
    pname = "bloodtest-packages";
    version = "0.1.0";
    src = locked;
    nativeBuildInputs = [
      blood
      cacert
      git
    ];
    buildPhase = ''
      export HOME=$TMPDIR BLOOD_PKG_CACHE=$out/cache
      blood pkg fetch
    '';
    installPhase = ''
      # The clone differs from one fetch to the next, and what was worked out from the code from one
      # system to the next. Neither is needed.
      rm -rf $out/cache/git $out/cache/ffi-symbols
      cp -r .blood/pkgs $out/pkgs
    '';
    dontFixup = true;
    outputHashMode = "recursive";
    outputHash = "sha256-zCMo3UKxkpdSG3jqWua6g2600Hq0LJSwvof3sRUYUdA=";
  };
  build =
    { flags, setup }:
    stdenv.mkDerivation {
      pname = "bloodtest-program";
      inherit version;
      src = lib.fileset.toSource {
        root = ../.;
        fileset = lib.fileset.unions [
          ../src
          ../package.blood
          ../package.lock
        ];
      };
      nativeBuildInputs = [ blood ];
      buildPhase = ''
        runHook preBuild
        export HOME=$TMPDIR BLOOD_OFFLINE=1 BLOOD_PKG_CACHE=$TMPDIR/cache
        mkdir .blood
        cp -r ${packages}/cache $TMPDIR/cache
        cp -r ${packages}/pkgs .blood/pkgs
        chmod -R u+w $TMPDIR/cache .blood
        ${setup}
        blood build bloodtest.main --release ${flags} -o bloodtest
        runHook postBuild
      '';
      installPhase = "install -Dm755 bloodtest $out/bin/bloodtest";
    };
  arch = stdenv.hostPlatform.parsed.cpu.name;
  # Where Blood looks for a C library to link in whole. Copies, as it does not trust links out of it.
  sysroot = runCommand "bloodtest-sysroot" { } ''
    mkdir -p $out/usr/include $out/usr/lib
    cp -rL ${lib.getDev musl}/include $out/usr/include/${arch}-linux-musl
    cp -rL ${lib.getLib musl}/lib $out/usr/lib/${arch}-linux-musl
  '';
  # For people without Nix: on Linux nothing but the kernel is asked for, and no recent processor.
  portable = build (
    if stdenv.hostPlatform.isLinux then
      {
        flags = "--target ${arch}-unknown-linux-musl";
        setup = "export BLOOD_MUSL_SYSROOT=${sysroot} BLOOD_CPU=generic";
      }
    else
      {
        flags = "";
        setup = "";
      }
  );
  host =
    {
      aarch64-darwin = "macos-arm64";
      aarch64-linux = "linux-arm64";
      x86_64-linux = "linux-x86_64";
    }
    .${stdenv.hostPlatform.system};
  # The file of a release that install.sh fetches.
  archive = runCommand "bloodtest-archive-${version}" { } ''
    mkdir $out
    cp ${portable}/bin/bloodtest ${../LICENSE} .
    mv *LICENSE LICENSE
    chmod 755 bloodtest
    chmod 644 LICENSE
    tar --sort=name --mtime=@1 --owner=0 --group=0 --numeric-owner -cf - bloodtest LICENSE | gzip -n > $out/bloodtest-${host}.tar.gz
  '';
in
runCommand "bloodtest-${version}"
  {
    pname = "bloodtest";
    inherit version;
    nativeBuildInputs = [ makeWrapper ];
    passthru = { inherit archive portable; };
    meta = {
      description = "Runs only the tests a change can reach, in eight languages";
      license = lib.licenses.mit;
      mainProgram = "bloodtest";
      platforms = blood.meta.platforms;
    };
  }
  ''
    # The test tools are those of who calls it, and so is Git, if there is one.
    makeWrapper ${
      build {
        flags = "";
        setup = "";
      }
    }/bin/bloodtest $out/bin/bloodtest --suffix PATH : ${lib.makeBinPath [ git ]}
  ''

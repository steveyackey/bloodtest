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
  writeShellScript,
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
    '';
    dontFixup = true;
    outputHashMode = "recursive";
    outputHash = "sha256-WHge8tfgpgnD+3YxMAhUjI846Rx3zVw6kguea0H8Bvw=";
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
        cp -r ${packages}/cache $TMPDIR/cache
        chmod -R u+w $TMPDIR/cache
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
  # blood-nix's clang links with glibc, whose start files and loader must not get into a program with
  # musl: it would end at once. Blood names musl's itself.
  cc = blood.passthru.cc;
  clang = writeShellScript "bloodtest-clang" ''
    for word in "$@"; do
      if [ "$word" = -static ]; then
        exec ${cc}/libexec/clang "$@" -B${cc}/gcc -L${cc}/gcc --ld-path=${cc}/libexec/ld
      fi
    done
    exec ${cc}/bin/clang "$@"
  '';
  # For people without Nix: on Linux nothing but the kernel is asked for, and no recent processor.
  portable = build (
    if stdenv.hostPlatform.isLinux then
      {
        flags = "--target ${arch}-unknown-linux-musl";
        setup = "export BLOOD_MUSL_SYSROOT=${sysroot} BLOOD_CPU=generic BLOOD_CC=${clang}";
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
    test "$(./bloodtest --version)" = "bloodtest ${version}" || { echo "the program of a release does not run"; exit 1; }
    ${lib.optionalString stdenv.hostPlatform.isLinux ''
      # It asks for no loader, which here would be one of Nix.
      ${stdenv.cc.bintools.bintools}/bin/readelf -lW bloodtest > headers
      if grep -E 'INTERP|DYNAMIC' headers; then exit 1; fi
    ''}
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

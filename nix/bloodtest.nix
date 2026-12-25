# bloodtest itself. A build has no network, so Blood's own packages are fetched before it, by Blood,
# which also checks them against package.lock.
{
  lib,
  stdenv,
  cacert,
  makeWrapper,
  git,
  blood,
}:
let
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
in
stdenv.mkDerivation {
  pname = "bloodtest";
  version = "0.1.0";
  src = lib.fileset.toSource {
    root = ../.;
    fileset = lib.fileset.unions [
      ../src
      ../package.blood
      ../package.lock
    ];
  };
  nativeBuildInputs = [
    blood
    makeWrapper
  ];
  buildPhase = ''
    runHook preBuild
    export HOME=$TMPDIR BLOOD_OFFLINE=1 BLOOD_PKG_CACHE=$TMPDIR/cache
    mkdir .blood
    cp -r ${packages}/cache $TMPDIR/cache
    cp -r ${packages}/pkgs .blood/pkgs
    chmod -R u+w $TMPDIR/cache .blood
    blood build bloodtest.main --release -o bloodtest
    runHook postBuild
  '';
  installPhase = ''
    runHook preInstall
    install -Dm755 bloodtest $out/bin/bloodtest
    # The test tools are those of who calls it, and so is Git, if there is one.
    wrapProgram $out/bin/bloodtest --suffix PATH : ${lib.makeBinPath [ git ]}
    runHook postInstall
  '';
  meta = {
    description = "Runs only the tests a change can reach, in eight languages";
    license = lib.licenses.mit;
    mainProgram = "bloodtest";
    platforms = blood.meta.platforms;
  };
}

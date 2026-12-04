# The `gimbal-snapshots` tool (snapshots/gimbal_snapshots.py; handoff 12).
# Its unit tests run on every build.
{ lib, stdenvNoCC, python3, makeWrapper, btrfs-progs, snapper, coreutils, libnotify }:
stdenvNoCC.mkDerivation {
  pname = "gimbal-snapshots";
  version = "1";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [ ./gimbal_snapshots.py ./test_gimbal_snapshots.py ];
  };
  nativeBuildInputs = [ makeWrapper python3 ];
  buildInputs = [ python3 ];
  dontConfigure = true;
  dontBuild = true;
  doCheck = true;
  checkPhase = ''
    runHook preCheck
    python3 -m unittest -v test_gimbal_snapshots
    runHook postCheck
  '';
  installPhase = ''
    runHook preInstall
    install -Dm755 gimbal_snapshots.py "$out/libexec/gimbal-snapshots"
    patchShebangs --host "$out/libexec/gimbal-snapshots"
    makeWrapper "$out/libexec/gimbal-snapshots" "$out/bin/gimbal-snapshots" \
      --prefix PATH : ${lib.makeBinPath [ btrfs-progs snapper coreutils libnotify ]}
    runHook postInstall
  '';
  meta = {
    description = "Keeps Gimbal OS home snapshots useful: space, growth checks, exclusions";
    license = lib.licenses.gpl3Plus;
    mainProgram = "gimbal-snapshots";
  };
}

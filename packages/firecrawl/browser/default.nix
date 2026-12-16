# AI8c: Gimbal's stand-in for Firecrawl's browser service, driving Camoufox
# (the same build and the same playwright-core / camoufox-js Camofox uses) and
# refusing every request to this computer, the home network or Tailscale.
# Its unit tests run after the install (no browser and no network needed).
{ lib, stdenvNoCC, nodejs, makeWrapper, xorg-server, xkbcomp, which, camofox, camoufox }:
let
  camofoxPkg = "${camofox}/lib/node_modules/@askjo/camofox-browser";
in
stdenvNoCC.mkDerivation {
  pname = "gimbal-firecrawl-browser";
  version = "0.1.0";
  src = lib.fileset.toSource {
    root = ./.;
    fileset = lib.fileset.unions [
      ./guard.mjs
      ./proxy.mjs
      ./server.mjs
      ./fixtures
      ./test
    ];
  };
  nativeBuildInputs = [ makeWrapper ];
  dontBuild = true;
  installPhase = ''
    runHook preInstall
    d=$out/lib/gimbal-firecrawl-browser
    mkdir -p $d $out/bin
    cp -r guard.mjs proxy.mjs server.mjs fixtures test $d/
    ln -s ${camofoxPkg}/node_modules $d/deps
    ln -s ${camofoxPkg}/lib $d/camofox-lib
    makeWrapper ${nodejs}/bin/node $out/bin/gimbal-firecrawl-browser \
      --add-flags $d/server.mjs \
      --set CAMOUFOX_EXECUTABLE ${camoufox}/lib/camoufox/camoufox-bin \
      --prefix PATH : ${lib.makeBinPath [ xorg-server xkbcomp which ]}
    runHook postInstall
  '';
  doInstallCheck = true;
  installCheckPhase = ''
    runHook preInstallCheck
    cd $out/lib/gimbal-firecrawl-browser
    HOME=$TMPDIR ${nodejs}/bin/node --test test/guard.test.mjs test/contract.test.mjs
    runHook postInstallCheck
  '';
  meta = {
    description = "Camoufox behind Firecrawl's browser contract, for Gimbal's AI tools";
    license = lib.licenses.gpl3Plus;
    mainProgram = "gimbal-firecrawl-browser";
  };
}

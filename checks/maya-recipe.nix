# HANDOFF-17: the Project Maya recipe. Run with
#   nix build .#checks.x86_64-linux.maya-recipe
#
# 1. A system with the recipe on (checks/maya-recipe/) installs gimbal-maya,
#    has the user service for the recipe's user only, and gives that user
#    (and no one else) a 100 GiB locked-memory limit through PAM, in the
#    user manager's PAM stack too. The reference machine without the recipe
#    has none of it.
# 2. The ROCm root Maya builds against has what maya.py looks for: clang++
#    in llvm/bin (not bin/), hipcc, hipBLAS, rocWMMA's headers and the
#    device libraries; the environment's wrapper exists.
# 3. gimbal-maya itself, with a scratch HOME, a stand-in for the environment
#    (GIMBAL_MAYA_ENV records the command) and no network: the models folder
#    rules, setup's settings and Maya's command line, and a move that
#    rewrites the configs' paths (and only whole paths).
{ pkgs, installed, plain }:
let
  inherit (pkgs) lib;
  cfg = installed.config;
  offCfg = plain.config;
  gimbalMaya = pkgs.callPackage ../packages/gimbal-maya { };
  outs = cfg: map (p: p.outPath or "") cfg.environment.systemPackages;
  isMaya = p: lib.hasPrefix "gimbal-maya" (p.name or "");
  memlockFor = cfg: lib.filter (l: l.item == "memlock" && l.domain == "gimbal") cfg.security.pam.loginLimits;
  systemdUserPam = cfg.security.pam.services.systemd-user.text or "";
  facts = {
    "the recipe installs gimbal-maya" = lib.any isMaya cfg.environment.systemPackages;
    "the user service runs gimbal-maya serve" =
      lib.hasSuffix "/bin/gimbal-maya serve" (cfg.systemd.user.services.gimbal-maya.serviceConfig.ExecStart or "");
    "the user service is only for the recipe's users" =
      (cfg.systemd.user.services.gimbal-maya.unitConfig.ConditionUser or [ ]) == [ "|gimbal" ];
    "the user service doesn't start at login" =
      (cfg.systemd.user.services.gimbal-maya.wantedBy or [ ]) == [ ];
    "memlock is 100 GiB for the recipe's user" =
      map (l: "${l.type} ${toString l.value}") (memlockFor cfg) == [ "- 104857600" ];
    "no one else gets Maya's memlock" =
      !(lib.any (l: l.item == "memlock" && toString l.value == "104857600" && l.domain != "gimbal")
        cfg.security.pam.loginLimits);
    "the user manager's PAM stack applies the limits" =
      lib.hasInfix "pam_limits.so" systemdUserPam;
    "without the recipe nothing of Maya is installed" =
      !(lib.any isMaya offCfg.environment.systemPackages)
      && !(offCfg.systemd.user.services ? gimbal-maya)
      && memlockFor offCfg == [ ];
  };
  failed = lib.attrNames (lib.filterAttrs (_: ok: !ok) facts);
  rocm = gimbalMaya.rocm;
in
assert lib.assertMsg (failed == [ ]) "Maya recipe: ${lib.concatStringsSep "; " failed}";
pkgs.runCommand "maya-recipe-check" { nativeBuildInputs = [ pkgs.jq ]; } ''
  set -euo pipefail

  echo "== the ROCm root (maya.py hip_clang and its HIP checks)"
  test -x ${rocm}/llvm/bin/clang++
  test -x ${rocm}/bin/hipcc
  ls ${rocm}/lib/libhipblas.so* > /dev/null
  test -f ${rocm}/include/rocwmma/rocwmma.hpp
  test -d ${rocm}/include/rocwmma/internal
  ls ${rocm}/amdgcn/bitcode/*.bc > /dev/null
  test -x ${gimbalMaya.env}/bin/gimbal-maya-env
  "${rocm}/bin/hipcc" --version | grep -q "HIP version: 7\."

  echo "== gimbal-maya, offline"
  export HOME=$TMPDIR/home
  export XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share XDG_STATE_HOME=$HOME/.local/state
  mkdir -p $HOME
  GM=${gimbalMaya}/bin/gimbal-maya
  # The environment's stand-in: records what Maya would run.
  cat > $TMPDIR/fake-env <<'SH'
  #!/bin/sh
  [ "$1" = "-c" ] && printf '%s\n' "$2" >> "$HOME/env-calls"
  SH
  chmod +x $TMPDIR/fake-env
  export GIMBAL_MAYA_ENV=$TMPDIR/fake-env
  export GIMBAL_MAYA_MIN_FREE_GB=0

  ! $GM where
  $GM --help | grep -q "gimbal-maya setup --models DIR"
  test -f ${gimbalMaya}/share/applications/maya.desktop
  grep -qx "Exec=gimbal-maya open" ${gimbalMaya}/share/applications/maya.desktop
  $GM check --models "$HOME/Maya-models"

  echo "-- a folder that can't be written to is refused"
  mkdir -p $TMPDIR/locked && chmod 555 $TMPDIR/locked
  msg=$($GM setup --here --models $TMPDIR/locked/models 2>&1) && exit 1
  echo "$msg" | grep -q "You can't write to $TMPDIR/locked"
  msg=$($GM check --models $TMPDIR/locked/models 2>&1) && exit 1
  [ "$msg" = "gimbal-maya: You can't write to $TMPDIR/locked." ]
  [ ! -e $XDG_CONFIG_HOME/gimbal-maya/settings.json ]

  echo "-- a drive with too little free space is refused"
  msg=$(GIMBAL_MAYA_MIN_FREE_GB=999999999 $GM setup --here --models '~/Maya-models' 2>&1) && exit 1
  echo "$msg" | grep -q "Maya's models need at least 999999999 GB"

  echo "-- setup: the folder, the settings and Maya's own setup"
  mkdir -p $XDG_DATA_HOME/gimbal-maya/project-maya/.git
  $GM setup --here --models '~/Maya-models' < /dev/null
  [ -d $HOME/Maya-models ]
  [ "$($GM where)" = "$HOME/Maya-models" ]
  [ "$(jq -r .version $XDG_CONFIG_HOME/gimbal-maya/settings.json)" = "${gimbalMaya.version}" ]
  grep -qxF "cd $XDG_DATA_HOME/gimbal-maya/project-maya && exec ./maya.sh --backend hip --setup --no-start --models-dir $HOME/Maya-models" $HOME/env-calls
  echo "-- a folder with a space"
  $GM setup --here --models "$HOME/AI models" < /dev/null
  grep -qF -- "--models-dir $HOME/AI\\ models" $HOME/env-calls
  $GM setup --here --models '~/Maya-models' < /dev/null

  echo "-- move: files, configs and only whole paths"
  clone=$XDG_DATA_HOME/gimbal-maya/project-maya
  old=$HOME/Maya-models
  mkdir -p $old/Hy4-Flash-Maya-XS/pack
  echo weights > $old/Hy4-Flash-Maya-XS/a.gguf
  echo pack > $old/Hy4-Flash-Maya-XS/pack/index
  cat > $clone/maya-hy4-flash-maya-xs.json <<EOF
  {"exe": "$clone/build-hip/maya-hy4", "args": ["--pack", "$old/Hy4-Flash-Maya-XS/pack", "--port", "8080"],
   "tokenizer": "$old-other/tok.json", "installer": {"models_dir": "$old", "gguf": "$old/Hy4-Flash-Maya-XS/a.gguf"}}
  EOF
  printf '#!/bin/sh\nexec x --config "%s" --models %s/Hy4 --keep %s-other\n' "$clone/maya-hy4-flash-maya-xs.json" "$old" "$old" \
    > $clone/run-maya-hy4-flash-maya-xs.sh
  new=$HOME/Big/Maya
  $GM move --models '~/Big/Maya'
  [ "$($GM where)" = "$new" ]
  [ "$(cat $new/Hy4-Flash-Maya-XS/a.gguf)" = weights ]
  [ "$(cat $new/Hy4-Flash-Maya-XS/pack/index)" = pack ]
  [ ! -e $old ]
  c=$clone/maya-hy4-flash-maya-xs.json
  [ "$(jq -r .installer.models_dir $c)" = "$new" ]
  [ "$(jq -r .installer.gguf $c)" = "$new/Hy4-Flash-Maya-XS/a.gguf" ]
  [ "$(jq -r '.args[1]' $c)" = "$new/Hy4-Flash-Maya-XS/pack" ]
  [ "$(jq -r .tokenizer $c)" = "$old-other/tok.json" ]
  [ "$(jq -r .exe $c)" = "$clone/build-hip/maya-hy4" ]
  [ -f $c.before-move ]
  grep -qF -- "--models $new/Hy4 --keep $old-other" $clone/run-maya-hy4-flash-maya-xs.sh
  grep -qF -- "--config \"$c\"" $clone/run-maya-hy4-flash-maya-xs.sh

  echo "-- move refusals"
  mkdir -p $HOME/full && touch $HOME/full/x
  ! $GM move --models $HOME/full 2>/dev/null
  ! $GM move --models $new/inside 2>/dev/null
  [ "$($GM where)" = "$new" ]

  echo "-- status"
  st=$($GM status)
  echo "$st"
  grep -qF "Models: $new" <<< "$st"
  grep -qF "Set up: maya-hy4-flash-maya-xs" <<< "$st"
  grep -qF "(Gimbal ships ${gimbalMaya.version})" <<< "$st"
  grep -qx "Running: no" <<< "$st"

  touch $out
''

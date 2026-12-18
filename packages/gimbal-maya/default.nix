# Project Maya on Gimbal OS (HANDOFF-17): the `gimbal-maya` command and the
# environment Maya's own setup and engine run in.
#
# Maya (github.com/mw00/project-maya, MIT) isn't packaged: its setup
# compiles an engine for the person's GPUs, makes a Python .venv with pip
# and downloads the model they pick. It expects a Linux with ROCm in one
# folder (ROCM_PATH), a C++ compiler and Python, so it runs inside an FHS
# environment built from Gimbal's nixpkgs:
# - ROCm (rocmPackages, 7.2.x) joined into one root, with ROCm's clang at
#   <root>/llvm/bin, where Maya looks for it (maya.py hip_clang);
# - Python 3 with venv and pip (pip's ready-built wheels need the FHS
#   libraries), CMake, Ninja, GCC, git and curl.
# Checked Dec 10, 2026 (handoff-17-logs/phase0.md): Maya v1.2.11's setup
# finds ROCm, the .venv imports cleanly and the Hy4-Flash engine compiles
# for gfx1100 in about 3 minutes, every library found. (That's a record of
# the check, not a pin: Maya follows its developer's latest release, and
# `gimbal-maya` clones and updates to it; HANDOFF-20.)
#
# AMD only for now: NVIDIA needs the CUDA toolkit (unfree) and Intel Arc
# oneAPI; neither is in this environment.
{ lib, stdenv, buildFHSEnv, symlinkJoin, runCommand, makeDesktopItem, rocmPackages
, python3, cmake, ninja, gcc, gnumake, git, curl, pkg-config, zlib, numactl, libdrm
, which, file, procps, pciutils, bash, coreutils, findutils, gnugrep, gnused, gawk
, jq, btrfs-progs, util-linux, diffutils, xdg-utils }:
let
  # Gimbal's own revision of the command and environment, not Maya's
  # version (HANDOFF-17 was 1; HANDOFF-20, following Maya's releases, 2;
  # HANDOFF-25, setup --model/--yes without a terminal, 3).
  version = "3";
  repo = "https://github.com/mw00/project-maya.git";
  r = rocmPackages;

  rocm = symlinkJoin {
    name = "gimbal-maya-rocm-${r.clr.version}";
    paths = with r; [
      clr hipcc hip-common hipblas hipblas-common hipblaslt rocblas rocwmma
      rocm-device-libs rocm-runtime rocm-comgr rocminfo rocm-smi rocprim
      hipcub rocthrust rocm-core rocm-cmake
    ];
    # clr links llvm/ to its compiler alone; Maya's build needs the whole
    # ROCm toolchain there (clang++ with the device libraries, lld, libomp).
    postBuild = ''
      rm -rf $out/llvm
      ln -s ${r.rocm-toolchain} $out/llvm
    '';
  };

  env = buildFHSEnv {
    name = "gimbal-maya-env";
    targetPkgs = p: [
      rocm python3 cmake ninja gcc gnumake git curl pkg-config zlib
      stdenv.cc.cc.lib numactl libdrm which file coreutils bash procps pciutils
    ];
    profile = ''
      export ROCM_PATH=${rocm}
      export HIP_PATH=${rocm}
      export HIP_DEVICE_LIB_PATH=${r.rocm-device-libs}/amdgcn/bitcode
    '';
    runScript = "bash";
  };

  desktop = makeDesktopItem {
    # maya.desktop: Gimbal Manager finds an app's launcher by the recipe id.
    name = "maya";
    desktopName = "Maya";
    genericName = "Local AI models";
    comment = "Runs big AI models on your own graphics cards, with a dashboard in your browser";
    exec = "gimbal-maya open";
    icon = "applications-science";
    categories = [ "Development" "Science" ];
    keywords = [ "AI" "LLM" "Project Maya" "models" ];
  };
in
runCommand "gimbal-maya-${version}" {
  passthru = { inherit version repo rocm env; };
  meta = {
    description = "Project Maya on Gimbal OS: its setup, models folder and background service";
    mainProgram = "gimbal-maya";
    platforms = [ "x86_64-linux" ];
  };
} ''
  mkdir -p $out/bin $out/share/applications $out/share/gimbal-maya
  install -m 444 ${./models.py} $out/share/gimbal-maya/models.py
  substitute ${./gimbal-maya.sh} $out/bin/gimbal-maya \
    --subst-var-by bash ${bash}/bin/bash \
    --subst-var-by path ${lib.makeBinPath [ coreutils findutils gnugrep gnused gawk jq git curl btrfs-progs util-linux diffutils xdg-utils ]} \
    --subst-var-by repo ${repo} \
    --subst-var-by env ${env}/bin/gimbal-maya-env \
    --subst-var-by models_py $out/share/gimbal-maya/models.py \
    --subst-var out
  chmod +x $out/bin/gimbal-maya
  ${bash}/bin/bash -n $out/bin/gimbal-maya
  ln -s ${desktop}/share/applications/* $out/share/applications/
''

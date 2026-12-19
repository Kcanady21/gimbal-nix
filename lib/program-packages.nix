# Program names -> the nixpkgs attribute that has them (gimbal-manager-
# prompts/M48-what-the-installer-asked-for.md, B1). An installer that checks
# `command -v glslangValidator` and stops gets offered the package with that
# program for another sandbox run. Gimbal Manager tries a program's own name
# and a search when it's not here, so this lists only names that search
# doesn't find or that land on the wrong package. Every attribute is checked
# to exist when the index is built (apps.nix). Plain data: no packages are
# pulled in by it.
{
  # C and C++ compilers (the sandbox already has gcc and make, M42 A1;
  # these are for an app that needs them afterwards).
  cc = "gcc";
  "c++" = "gcc";
  "g++" = "gcc";
  clang = "clang";
  "clang++" = "clang";

  # Rust: rustup's own programs, so a project's rust-toolchain.toml picks
  # the version (PengVIn needs rustup and cargo together).
  cargo = "rustup";
  rustc = "rustup";
  rustup = "rustup";

  # Shaders and graphics
  glslangValidator = "glslang";
  glslc = "shaderc";
  spirv-opt = "spirv-tools";
  vulkaninfo = "vulkan-tools";
  glxinfo = "mesa-demos";

  # Build tools
  make = "gnumake";
  cmake = "cmake";
  ninja = "ninja";
  meson = "meson";
  pkg-config = "pkg-config";
  bison = "bison";
  flex = "flex";
  protoc = "protobuf";
  nasm = "nasm";
  patchelf = "patchelf";

  # Languages
  node = "nodejs";
  npm = "nodejs";
  npx = "nodejs";
  python = "python3";
  go = "go";
  java = "jdk";
  javac = "jdk";

  # Archives and tools installers look for
  "7z" = "p7zip";
  zstd = "zstd";
  jq = "jq";
  git = "git";
  gh = "gh";
  sqlite3 = "sqlite";

  # Radicle (PengVIn's installer needs it on the PATH)
  rad = "radicle-node";
  git-remote-rad = "radicle-node";
  radicle-node = "radicle-node";
}

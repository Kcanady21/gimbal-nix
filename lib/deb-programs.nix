# Debian package names that install programs -> the nixpkgs packages that
# provide them, for install-command translation (gimbal-manager-prompts/
# SCOPE-APPS.md, P6c2; Debian only, A13). A script's `apt-get install git
# jq` becomes these packages, installed system-wide through apps.json's
# `translated` list. Libraries come from lib/deb-depends.nix instead and go
# to nix-ld. Free software only: every name here installs without allowing
# unfree packages. Checked against nixpkgs 8ce6465 on 2026-12-03.
pkgs:
with pkgs;
{
  # Browsers an install script asks apt for (Brave's install.sh).
  brave-browser = [ brave ];
  brave-origin = [ brave-origin ];

  # Version control and downloads
  git = [ git ];
  git-lfs = [ git-lfs ];
  aria2 = [ aria2 ];
  rsync = [ rsync ];

  # Build tools
  build-essential = [ gcc gnumake binutils ];
  gcc = [ gcc ];
  "g++" = [ gcc ];
  make = [ gnumake ];
  binutils = [ binutils ];
  cmake = [ cmake ];
  ninja-build = [ ninja ];
  meson = [ meson ];
  autoconf = [ autoconf ];
  automake = [ automake ];
  libtool = [ libtool ];
  pkg-config = [ pkg-config ];
  pkgconf = [ pkg-config ];
  clang = [ clang ];
  llvm = [ llvm ];
  lld = [ lld ];
  gdb = [ gdb ];
  valgrind = [ valgrind ];
  nasm = [ nasm ];
  protobuf-compiler = [ protobuf ];
  patchelf = [ patchelf ];
  strace = [ strace ];

  # Languages
  python3 = [ python3 ];
  python3-venv = [ python3 ];
  python-is-python3 = [ python3 ];
  pipx = [ pipx ];
  nodejs = [ nodejs ];
  npm = [ nodejs ];
  golang-go = [ go ];
  golang = [ go ];
  ruby = [ ruby ];
  ruby-full = [ ruby ];
  php-cli = [ php ];
  perl = [ perl ];
  lua5_4 = [ lua ];
  default-jre = [ jdk21 ];
  default-jdk = [ jdk21 ];
  openjdk-21-jre = [ jdk21 ];
  openjdk-21-jdk = [ jdk21 ];
  openjdk-17-jre = [ jdk17 ];
  openjdk-17-jdk = [ jdk17 ];
  tk = [ tk ];

  # Terminal tools
  jq = [ jq ];
  yq = [ yq-go ];
  fzf = [ fzf ];
  ripgrep = [ ripgrep ];
  fd-find = [ fd ];
  tree = [ tree ];
  file = [ file ];
  bc = [ bc ];
  gawk = [ gawk ];
  pv = [ pv ];
  dialog = [ dialog ];
  expect = [ expect ];
  tmux = [ tmux ];
  zsh = [ zsh ];
  fish = [ fish ];
  vim = [ vim ];
  neovim = [ neovim ];
  htop = [ htop ];
  lsof = [ lsof ];
  inotify-tools = [ inotify-tools ];
  httpie = [ httpie ];
  sqlite3 = [ sqlite ];
  postgresql-client = [ postgresql ];
  redis-tools = [ redis ];

  # Archives
  unzip = [ unzip ];
  zip = [ zip ];
  p7zip-full = [ p7zip ];
  "7zip" = [ p7zip ];
  zstd = [ zstd ];
  lz4 = [ lz4 ];
  bzip2 = [ bzip2 ];

  # Network
  openssh-client = [ openssh ];
  socat = [ socat ];
  net-tools = [ nettools ];
  iproute2 = [ iproute2 ];
  dnsutils = [ dnsutils ];
  bind9-dnsutils = [ dnsutils ];
  whois = [ whois ];
  mtr = [ mtr ];
  mtr-tiny = [ mtr ];
  nmap = [ nmap ];
  sshpass = [ sshpass ];
  libnss3-tools = [ nssTools ];
  openssl = [ openssl ];

  # Desktop and media
  ffmpeg = [ ffmpeg ];
  ffmpegthumbnailer = [ ffmpegthumbnailer ];
  imagemagick = [ imagemagick ];
  mpv = [ mpv ];
  vlc = [ vlc ];
  xclip = [ xclip ];
  wl-clipboard = [ wl-clipboard ];
  xdotool = [ xdotool ];
  wmctrl = [ wmctrl ];
  zenity = [ zenity ];
  desktop-file-utils = [ desktop-file-utils ];
  v4l-utils = [ v4l-utils ];

  # Hardware and disks
  pciutils = [ pciutils ];
  usbutils = [ usbutils ];
  smartmontools = [ smartmontools ];
  exfatprogs = [ exfatprogs ];
  ntfs-3g = [ ntfs3g ];
  cifs-utils = [ cifs-utils ];
  nfs-common = [ nfs-utils ];
  fuse3 = [ fuse3 ];

  # Programs CRAN's R packages ask for (HANDOFF-16; see the development
  # packages in lib/deb-depends.nix). Not here: ggobi (gone from nixpkgs),
  # saint and tk-table (not in nixpkgs).
  bowtie2 = [ bowtie2 ];
  bwidget = [ tclPackages.bwidget ];
  coinor-symphony = [ symphony ];
  dcraw = [ dcraw ];
  "dotnet-runtime-8.0" = [ dotnet-runtime_8 ];
  "dotnet-runtime-10.0" = [ dotnet-runtime_10 ];
  gdal-bin = [ gdal ];
  gsfonts = [ gyre-fonts ];
  haveged = [ haveged ];
  imagej = [ imagej ];
  jags = [ jags ];
  libimage-exiftool-perl = [ exiftool ];
  mysql-server = [ mariadb ];
  osmium-tool = [ osmium-tool ];
  pandoc = [ pandoc ];
  pari-gp = [ pari ];
  patch = [ gnupatch ];
  poppler-data = [ poppler_data ];
  protobuf-compiler-grpc = [ grpc ];
  saga = [ saga ];
  tcl = [ tcl ];
  tesseract-ocr-eng = [ tesseract ];
  texlive = [ texliveSmall ];
  wget = [ wget ];
  xz-utils = [ xz ];
  blender = [ blender ];
  # pak's "rust" and "chrome" rules have no Ubuntu package (rustup's script,
  # a PPA); the install bridge asks for these instead, as Ubuntu's apt has.
  rustc = [ rustc ];
  cargo = [ cargo ];
  # Debian's rustup (bookworm and later) and glslang's tools, which
  # build-from-source installers ask for (PengVIn, M48).
  rustup = [ rustup ];
  glslang-tools = [ glslang ];
  chromium = [ chromium ];
}

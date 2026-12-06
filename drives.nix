# Drives mounted at start (gimbal-manager-prompts/M3-drives.md): Gimbal
# Manager's Settings → Drives asks gimbald, which writes drives.json beside
# configuration.nix; mkInstalledSystem passes its path as `drivesFile`. The
# VM and the installer USB have none.
#
# Each entry becomes a fileSystems entry (NixOS generates /etc/fstab from
# them; nothing edits it by hand):
# - by UUID (DR3), or for an encrypted drive its unlocked name;
# - `nofail` and a 5 s device timeout, so a missing drive never stops the
#   start, and `x-systemd.automount`, so it's mounted on first use (DR2);
# - `x-gvfs-show`, so Gimbal Files lists it;
# - NTFS (the kernel's ntfs3), exFAT and FAT owned by the user who added it
#   (DR6).
# An encrypted drive (LUKS) also gets a crypttab line: its password is asked
# on the start screen and the start waits for it, up to 30 s (Kyle); three
# wrong tries, no answer in 30 s, or the drive not connected within 5 s, and
# the start goes on without it (DR9). Enter and Escape can't skip it.
# Not `nofail` there: with it systemd doesn't wait and the question was left
# unanswered behind the desktop (build VM). Without it the unlock is a hard
# step of cryptsetup.target, which the start only wants, so it never stops
# the start.
# The logic matches gm_core::drives in gimbal-manager.
{ lib, drivesFile ? null, ... }:
let
  file =
    if drivesFile != null && builtins.pathExists drivesFile
    then builtins.fromJSON (builtins.readFile drivesFile)
    else { version = 1; drives = [ ]; };
  drives = file.drives or [ ];
  timeout = "5s";
  passwordTimeout = "30s";
  kernelType = t: if t == "ntfs" then "ntfs3" else t;
  ownerOptions = t: builtins.elem t [ "ntfs" "exfat" "vfat" ];
  short = uuid: lib.toLower (builtins.substring 0 12 (builtins.head (lib.splitString "-" uuid)));
  mapperName = d: "gimbal-${short d.uuid}";
  device = d:
    if d.encrypted or false
    then "/dev/mapper/${mapperName d}"
    else "/dev/disk/by-uuid/${d.uuid}";
  options = d:
    [
      "nofail"
      "x-systemd.device-timeout=${timeout}"
      "x-systemd.automount"
      "x-systemd.idle-timeout=0"
      "x-gvfs-show"
    ]
    ++ lib.optional ((d.label or "") != "") "x-gvfs-name=${lib.escapeURL d.label}"
    ++ lib.optional (d.readOnly or false) "ro"
    ++ lib.optionals (ownerOptions d.fsType) [
      "uid=${toString (d.uid or 1000)}"
      "gid=${toString (d.gid or 100)}"
      "umask=022"
    ];
  encrypted = builtins.filter (d: d.encrypted or false) drives;
in
{
  # The tools for these filesystems (ntfs-3g also answers gimbald's
  # "did Windows leave it hibernated?" check).
  boot.supportedFilesystems = [ "ntfs" "exfat" "xfs" ];

  fileSystems = builtins.listToAttrs (map
    (d: {
      name = d.mountPoint;
      value = {
        device = device d;
        fsType = kernelType d.fsType;
        options = options d;
      };
    })
    drives);

  environment.etc.crypttab = lib.mkIf (encrypted != [ ]) {
    text = lib.concatMapStrings
      (d: "${mapperName d} UUID=${d.uuid} none luks,tries=3,timeout=${passwordTimeout},x-systemd.device-timeout=${timeout}\n")
      encrypted;
  };
}

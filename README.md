# Gimbal OS

Gimbal OS is a NixOS-based desktop. It is described entirely by the Nix code in
this repository: the desktop, its defaults and the installer are all inputs to
one flake. Each installed machine builds its own system from that description,
and every change becomes a generation that can be rolled back from the boot
menu.

What it ships today:

- **Mango**, a wlroots compositor, with the **Noctalia** shell;
- **Gimbal Session**, which starts the desktop and keeps its session handling;
- **Gimbal Files**, the file manager and Open/Save dialog;
- sane idle, lock, sleep and hibernate defaults;
- Btrfs snapshots, Limine generations and optional disk encryption;
- a laptop profile with hibernation and a desktop profile with zram;
- a live installer ISO.

The base is the stable NixOS release (currently 26.11). Mesa and Linux
firmware come from `nixos-unstable`; the kernel follows nixpkgs, with a
recorded `kernel-skip.json` to keep a kernel when one has to be skipped by
hand.

## Installing

1. There is no published ISO to download yet. Build
   `gimbal-installer-x86_64.iso` from a clean checkout (see
   [Building the installer ISO](#building-the-installer-iso)), check its
   `.sha256` file, and write the ISO to a USB stick. Published ISOs will come
   later.
2. Boot it in UEFI mode. The installer needs internet access (it fetches
   packages from `cache.nixos.org`); use `nmtui` for Wi-Fi if there is no wired
   connection.
3. Run the installer as root:

   ```sh
   sudo gimbal-install --disk /dev/nvme0n1 --profile laptop
   ```

   Use `--profile desktop` for a desktop. The installer asks for the keyboard
   layout, your user name and full name, the time zone, the language,
   snapshots, encryption (off unless you choose it), your password and the
   disk confirmation before it erases anything. `gimbal-install --help` lists
   the non-interactive options.

   A graphical installer can drive the same script: `gimbal-install probe
   --json` describes the computer, and `gimbal-install run --answers FILE
   --confirm-erase DISK --events` installs from a JSON answers file, with the
   secrets on stdin and JSON progress events on stdout.

The laptop profile needs a swap file at least as large as RAM, because it uses
hibernation. The desktop profile uses zram, plus a disk swap file behind it
when the machine has 8 GiB of RAM or less.

The installer refuses removable media and the stick it booted from unless
`--allow-removable` is passed.

## Updates

Every installed system's `/etc/nixos/flake.nix` points at the `stable` branch
of this repository:

```nix
inputs.gimbal.url = "github:Kcanady21/gimbal-nix/stable";
```

`main` is where development happens. Installed systems follow `stable`, which
is moved forward after a handoff is reviewed. To update a machine:

```sh
sudo nix flake update gimbal --flake /etc/nixos
sudo nixos-rebuild dry-build --flake /etc/nixos#gimbal
sudo nixos-rebuild switch --flake /etc/nixos#gimbal
```

A dedicated `gimbal update` command is planned. Until it exists, run the
commands in that order. In the dry build's "will be built" list, look for a
`linux-*.drv`. If one is listed, do not switch: the update would compile a
kernel, so keep the current kernel and wait for an update Nix can fetch. That
check is manual for now. The previous generation stays in the Limine menu.

Rolling back needs no network: pick the previous generation in the boot menu.

## Building the installer ISO

Build the ISO from a clean checkout of a commit that is on `stable`:

```sh
nix build .#installer-iso
```

The flake refuses to build the installer from a dirty tree, because the ISO
embeds its own commit and the installer uses it to decide whether GitHub's
`stable` is the same, newer, or too new for this ISO. The build output is
`result/iso/gimbal-installer-x86_64.iso`.

## Release steps (maintainers)

1. Work on `main`. Commit with the noreply author and keep the tree clean.
2. Run the tests and review the changes.
3. Move `stable` to the reviewed commit:

   ```sh
   git push origin main:stable
   ```

4. Build the ISO from that same commit. The commit must be on `stable`, so a
   fresh install can always fetch its own version from GitHub.
5. Publish the ISO next to its `.sha256` file.

The installer tries GitHub `stable` first. If it cannot be reached, or if
`stable` needs a newer installer than this ISO carries, the install falls back
to the copy on the ISO. Either way the installed flake points at GitHub
`stable`, so the next update comes from there.

Existing installs that were made before this scheme can be converted once,
after this repository is public:

```sh
curl -fsSLo /tmp/migrate-to-github.sh https://raw.githubusercontent.com/Kcanady21/gimbal-nix/stable/installer/migrate-to-github.sh
sudo bash /tmp/migrate-to-github.sh
```

It backs up `/etc/nixos`, rewrites the Gimbal input to GitHub `stable`, checks
that the update would not compile a kernel, switches, and only then removes the
old copy in `/etc/nixos/gimbal/`. If any step fails, it restores the backup.

## License

GNU General Public License v3.0. See [LICENSE](LICENSE).

The proprietary applications in `packages/` are Nix expressions that download
an installer or release from its vendor at build time; the vendor's files are
not stored in this repository.

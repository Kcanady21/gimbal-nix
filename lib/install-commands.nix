# Install commands that nixpkgs has an app for (gimbal-manager-prompts/
# SCOPE-APPS.md, P6a): the installer's link, normalized the way Gimbal
# Manager does it (no scheme, no `www.`, no query, no trailing `/`), -> the
# nixpkgs attribute and the app's name. A pasted
# `curl -fsSL https://claude.ai/install.sh | bash` is offered as the NixOS
# version. A key also matches longer paths under it (`astral.sh/uv` matches
# `astral.sh/uv/install.sh`).
#
# `selfUpdating`: the vendor's install updates itself, usually sooner than
# nixpkgs; the choice screen says so. `pname` where it differs from the
# attribute (allowUnfreePredicate).
#
# Only plain packages. Installers that set up a system service (Ollama,
# Tailscale, Docker, k3s) wait for the translation layer's service list
# (P6c). Checked against nixpkgs 8ce6465 (gimbal-nix's pin), 2026-12-03.
{
  # AI coding tools
  "claude.ai/install.sh" = { attr = "claude-code"; name = "Claude Code"; selfUpdating = true; };
  "opencode.ai/install" = { attr = "opencode"; name = "OpenCode"; selfUpdating = true; };
  "cursor.com/install" = { attr = "cursor-cli"; name = "Cursor CLI"; selfUpdating = true; };
  "ampcode.com/install.sh" = { attr = "amp-cli"; name = "Amp"; selfUpdating = true; };
  "aider.chat/install.sh" = { attr = "aider-chat"; name = "Aider"; };
  "github.com/block/goose/releases/download/stable/download_cli.sh" = { attr = "goose-cli"; name = "Goose"; };

  # Languages and package managers
  "astral.sh/uv" = { attr = "uv"; name = "uv"; selfUpdating = true; };
  "bun.sh/install" = { attr = "bun"; name = "Bun"; selfUpdating = true; };
  "deno.land/install.sh" = { attr = "deno"; name = "Deno"; selfUpdating = true; };
  "deno.land/x/install" = { attr = "deno"; name = "Deno"; selfUpdating = true; };
  "sh.rustup.rs" = { attr = "rustup"; name = "rustup"; selfUpdating = true; };
  "get.pnpm.io/install.sh" = { attr = "pnpm"; name = "pnpm"; selfUpdating = true; };
  "get.volta.sh" = { attr = "volta"; name = "Volta"; };
  "fnm.vercel.app/install" = { attr = "fnm"; name = "fnm"; };
  "pixi.sh/install.sh" = { attr = "pixi"; name = "Pixi"; selfUpdating = true; };
  "install.python-poetry.org" = { attr = "poetry"; name = "Poetry"; selfUpdating = true; };
  "mise.run" = { attr = "mise"; name = "mise"; selfUpdating = true; };
  "raw.githubusercontent.com/leanprover/elan/master/elan-init.sh" = { attr = "elan"; name = "elan (Lean)"; selfUpdating = true; };

  # Editors and terminal tools
  "zed.dev/install.sh" = { attr = "zed-editor"; name = "Zed"; selfUpdating = true; };
  "starship.rs/install.sh" = { attr = "starship"; name = "Starship"; };
  "ohmyposh.dev/install.sh" = { attr = "oh-my-posh"; name = "Oh My Posh"; };
  "setup.atuin.sh" = { attr = "atuin"; name = "Atuin"; };
  "get.chezmoi.io" = { attr = "chezmoi"; name = "chezmoi"; };
  "direnv.net/install.sh" = { attr = "direnv"; name = "direnv"; };
  "raw.githubusercontent.com/ajeetdsouza/zoxide/main/install.sh" = { attr = "zoxide"; name = "zoxide"; };

  # Cloud tools
  "fly.io/install.sh" = { attr = "flyctl"; name = "flyctl"; selfUpdating = true; };
  "railway.com/install.sh" = { attr = "railway"; name = "Railway CLI"; };
  "railway.app/install.sh" = { attr = "railway"; name = "Railway CLI"; };
  "rclone.org/install.sh" = { attr = "rclone"; name = "rclone"; };
}

# The Ollama recipe (gimbal-manager-prompts/P6d, C1): NixOS's Ollama
# service with the Vulkan build, which uses AMD, Intel and NVIDIA graphics
# without ROCm or CUDA and falls back to the processor. It listens on
# 127.0.0.1:11434 only, so the `ollama` command reaches it without any
# group; no models are downloaded.
{ config, lib, pkgs, ... }:
let
  users = config.gimbal.recipes.ollama.users;
  # M41: Gimbal OS's nixpkgs or NixOS's rolling builds (apps.nix).
  p = config.gimbal.recipePkgs.ollama or pkgs;
in
{
  options.gimbal.recipes.ollama.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up Ollama with Gimbal Manager (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    services.ollama = {
      enable = true;
      package = p.ollama-vulkan;
    };
  };
}

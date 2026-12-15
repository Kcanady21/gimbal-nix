# The R recipe (HANDOFF-16): R set up so installing packages works as on any
# computer. R comes from R's own nixpkgs snapshot (flake input nixpkgs-r)
# with an R home of its own (packages/gimbal-r): every R session finds the
# compilers and the person's R profile (~/.local/state/gimbal-r/profile), a
# per-user Nix profile holding the system libraries packages need. `gimbal-r`
# adds to it without a password or a rebuild.
#
# Up front this installs only R and the compilers (in R's own closure);
# RStudio uses the same R whenever it's installed (lib/deb-extra-env.nix).
# Each person's projects folder and RStudio start folder are set by
# `gimbal-r setup --projects DIR`, run as them (Gimbal Manager's welcome and
# Store, Phase 4), and kept in ~/.config/gimbal-r/settings.json.
{ config, lib, gimbalR, ... }:
let
  users = config.gimbal.recipes.r.users;
  # M45: a pinned R recipe builds gimbal-r against its pinned snapshot.
  r = config.gimbal.recipePkgs.r or { };
  gimbalR' = r.gimbalR or gimbalR;
in
{
  options.gimbal.recipes.r.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up R with Gimbal Manager (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    environment.systemPackages = [ gimbalR' ];

    # After a Gimbal OS update moves R's snapshot, each person's R profile
    # is rebuilt from the new one at their next login, in the background
    # and at low priority. Compiled packages keep working: they find their
    # libraries through the profile's fixed path, by name.
    systemd.user.services.gimbal-r-update = {
      description = "Bring your R libraries up to Gimbal OS's R";
      wantedBy = [ "default.target" ];
      # One line per person: any of them may run it.
      unitConfig.ConditionUser = map (u: "|${u}") users;
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${gimbalR'}/bin/gimbal-r update --if-stale";
        Nice = 19;
        IOSchedulingClass = "idle";
      };
    };
  };
}

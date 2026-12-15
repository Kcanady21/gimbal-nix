# The Project Maya recipe (HANDOFF-17): Maya runs big AI models on the
# person's own AMD graphics cards. Maya isn't packaged: `gimbal-maya`
# (packages/gimbal-maya) clones it, runs Maya's own setup in Gimbal's Maya
# environment with the models folder the person chose (Gimbal Manager asks
# "Where should Maya keep its models?"), and starts it as a user service.
#
# What the system needs, checked on Kyle's desktop Dec 10, 2026:
# - the environment and the command (everything Maya builds with);
# - a locked-memory limit of 100 GiB for the recipe's users: Maya's engines
#   lock (mlock) the experts they copy into RAM (Maya's docs: SETTINGS.md
#   "Locked-memory limit", DOCKER.md `--ulimit memlock=-1`), and Gimbal's
#   default is 8 MiB. Maya suggests no limit; 100 GiB is what Kyle's Maya ran
#   with on his old system (Nov 21) and keeps a runaway program from locking
#   all of a 128 GB computer's memory (Kyle, Dec 10). Through PAM, so it
#   reaches the user manager (systemd-user's PAM stack has pam_limits) and
#   every terminal; only these users get it. It's a ceiling: nothing is
#   locked unless a program asks.
# - nothing for systemd-oomd: gimbal-session monitors the user manager at
#   50% memory pressure (S2). Maya runs in its own service, so a kill there
#   ends Maya, not the session; left as it is until a real load shows a
#   problem (HANDOFF-17 report).
# The models themselves are the person's (any drive); removing the recipe
# leaves them alone.
{ config, lib, pkgs, ... }:
let
  users = config.gimbal.recipes.maya.users;
  # pam_limits counts memlock in KiB: 100 GiB.
  memlockKiB = 100 * 1024 * 1024;
  # M45: a pinned Maya recipe builds gimbal-maya from the pinned set.
  p = config.gimbal.recipePkgs.maya or pkgs;
  gimbalMaya = p.callPackage ../packages/gimbal-maya { };
in
{
  options.gimbal.recipes.maya.users = lib.mkOption {
    type = lib.types.listOf lib.types.str;
    default = [ ];
    description = "Users who set up Project Maya with Gimbal Manager (apps.json).";
  };

  config = lib.mkIf (users != [ ]) {
    environment.systemPackages = [ gimbalMaya ];

    security.pam.loginLimits = map (u: {
      domain = u;
      type = "-";
      item = "memlock";
      value = toString memlockKiB;
    }) users;

    # Started by `gimbal-maya start` / `open` (the app launcher's Maya),
    # never at login: a loaded model holds most of the RAM and VRAM.
    systemd.user.services.gimbal-maya = {
      description = "Project Maya";
      unitConfig.ConditionUser = map (u: "|${u}") users;
      serviceConfig = {
        Type = "exec";
        ExecStart = "${gimbalMaya}/bin/gimbal-maya serve";
        # Maya saves its caches on the way out; give it time.
        TimeoutStopSec = 90;
        Restart = "no";
      };
    };
  };
}

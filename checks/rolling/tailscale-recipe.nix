# HANDOFF-21 T6: Tailscale from unstable with Gimbal's Tailscale recipe.
#   nix build .#checks.x86_64-linux.rolling-tailscale
#
# A sandboxed VM with the recipe on (recipes/tailscale.nix) for one user,
# no network: tailscaled starts and is the package the recipe chose;
# `tailscale version` is that version; `tailscale status --json` answers
# (signed out); the recipe's --operator lets the user run `tailscale set`
# without root, and nobody else; and Gimbal Manager's own exit-node command
# (`gimbal-manager --exit-node status|list`, gm-core's tailscale.rs and
# exit_nodes.rs) reads the new version's output. The fields gm-core reads
# for a signed-in computer are checked by name against the new version's
# output too; the output is kept in the result (tailscale/).
# Every failure prints a line starting "FAIL:".
{ pkgs, lib, rollingFor, gimbalManager }:
let
  tailscale = rollingFor.tailscale.tailscale;
in
pkgs.testers.runNixOSTest {
  name = "rolling-tailscale";

  nodes.machine = { ... }: {
    imports = [ ../../recipes/tailscale.nix ];
    _module.args = { inherit rollingFor; };
    gimbal.recipes.tailscale.users = [ "alice" ];
    users.users.alice.isNormalUser = true;
    users.users.bob.isNormalUser = true;
    environment.systemPackages = [ gimbalManager pkgs.jq ];
    documentation.enable = false;
    system.stateVersion = "26.11";
  };

  testScript = ''
    import json

    def fail(msg):
        print(f"FAIL: {msg}")
        raise Exception(msg)

    def check(cond, msg):
        if not cond:
            fail(msg)

    def keep(name, text):
        machine.succeed(f"mkdir -p /tmp/keep && cat > /tmp/keep/{name} <<'GIMBAL_EOF'\n{text}\nGIMBAL_EOF")
        machine.copy_from_machine(f"/tmp/keep/{name}", "tailscale")

    machine.wait_for_unit("tailscaled.service")

    with subtest("tailscaled is the recipe's package"):
        exe = machine.succeed("readlink -f /proc/$(systemctl show -p MainPID --value tailscaled)/exe").strip()
        print(exe)
        check(exe.startswith("${tailscale}"), f"tailscaled runs {exe}, not ${tailscale}")
        out = machine.succeed("tailscale version")
        print(out)
        check(out.splitlines()[0].strip() == "${tailscale.version}",
              f"tailscale version says {out.splitlines()[0]!r}, not ${tailscale.version}")

    with subtest("tailscale status --json answers, signed out"):
        machine.wait_until_succeeds("tailscale status --json >/dev/null", timeout=60)
        raw = machine.succeed("tailscale status --json")
        keep("status.json", raw)
        s = json.loads(raw)
        print({k: s.get(k) for k in ("Version", "BackendState")})
        check(s.get("BackendState") in ("NeedsLogin", "Stopped", "NoState", "Starting"),
              f"signed-out BackendState is {s.get('BackendState')!r}")

    with subtest("the recipe's operator runs tailscale set without root"):
        machine.wait_until_succeeds("systemctl show -p ActiveState --value tailscaled-set | grep -qE 'active|inactive'", timeout=60)
        machine.wait_until_succeeds("tailscale debug prefs | jq -e '.OperatorUser == \"alice\"'", timeout=60)
        machine.succeed("sudo -u alice tailscale set --hostname=gimbal-test")
        code, out = machine.execute("sudo -u bob tailscale set --hostname=not-bob 2>&1")
        check(code != 0, "a user who isn't the operator could run tailscale set")

    with subtest("Gimbal Manager reads the new version's output"):
        prefs = machine.succeed("sudo -u alice tailscale debug prefs")
        keep("prefs.json", prefs)
        p = json.loads(prefs)
        # gm-core/src/tailscale.rs lan_from_prefs.
        check("ExitNodeAllowLANAccess" in p, "tailscale debug prefs has no ExitNodeAllowLANAccess")
        for sub in ("status", "list"):
            code, out = machine.execute(f"sudo -u alice HOME=/tmp/gm-{sub} gimbal-manager --exit-node {sub} 2>&1")
            print(f"gimbal-manager --exit-node {sub}: {out}")
            keep(f"exit-node-{sub}.json", out)
            check(code == 0, f"gimbal-manager --exit-node {sub} failed: {out.strip()[-200:]}")
            json.loads(out.strip().splitlines()[-1])
        # The fields gm-core reads for a signed-in computer (Raw, RawPeer,
        # RawTailnet in gm-core/src/tailscale.rs) that a signed-out one has
        # too. Peer, CurrentTailnet and Location only appear signed in.
        for key in ("BackendState", "AuthURL", "Self"):
            check(key in s, f"tailscale status --json has no {key}")
        me = s.get("Self") or {}
        for key in ("ID", "HostName", "DNSName", "TailscaleIPs", "Online"):
            check(key in me, f"tailscale status --json's Self has no {key}")
  '';
}

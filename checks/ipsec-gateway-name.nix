# HANDOFF-15: IPsec VPNs typed in with a gateway name. HANDOFF-26: an IPsec
# VPN that's on stays connected through an update; new IPsec settings apply
# once no IPsec VPN is on. Run with
#   nix build .#checks.x86_64-linux.ipsec-gateway-name
#
# Two machines on one network:
# Not a .test name: pluto's resolver (libunbound) answers every .test name
# "does not exist" by itself (a reserved test domain), DNSSEC or not.
#
# - gw: a FIT-like gateway (IKEv1 aggressive mode, group key + XAuth, as in
#   M10's VM check) and a DNS server (dnsmasq) that knows gw.vpn-school.net and
#   nothing else. Like many home routers it passes no DNSSEC signatures.
# - client: Gimbal's network.nix with NetworkManager. It boots with the old
#   libreswan settings (no dnssec-enable line) and then updates, with a VPN
#   on, to network.nix as it is now (the "updated" specialisation).
#
# Test secrets only.
{ pkgs, lib }:

let
  groupKey = "test-group-key-not-secret";

  # network.nix's libreswan settings before HANDOFF-15.
  oldSetup = options: options.services.libreswan.configSetup.default + ''
    ikev1-policy=accept
  '';
in
pkgs.testers.nixosTest {
  name = "ipsec-gateway-name";

  nodes.gw = { config, ... }:
    let ip = config.networking.primaryIPAddress; in
    {
      services.libreswan = {
        enable = true;
        configSetup = lib.mkAfter ''
          ikev1-policy=accept
        '';
        connections.fitlike = ''
          keyexchange=ikev1
          aggressive=yes
          authby=secret
          ike=aes128-sha2_256-modp2048
          esp=aes128-sha2_256
          left=${ip}
          leftid=@gw.test
          leftsubnet=0.0.0.0/0
          leftxauthserver=yes
          leftmodecfgserver=yes
          right=%any
          rightid=@m10-group
          rightxauthclient=yes
          rightmodecfgclient=yes
          rightaddresspool=10.98.0.10-10.98.0.20
          xauthby=alwaysok
          modecfgpull=yes
          auto=add
        '';
      };
      environment.etc."ipsec.d/fitlike.secrets" = {
        text = ''@gw.test @m10-group : PSK "${groupKey}"'';
        mode = "600";
      };

      # A DNS server with no upstream: it answers gw.vpn-school.net, says "no such
      # name" for anything else under vpn-school.net, and has no DNSSEC data.
      services.dnsmasq = {
        enable = true;
        resolveLocalQueries = false;
        settings = {
          no-resolv = true;
          bind-interfaces = true;
          listen-address = ip;
          local = "/vpn-school.net/";
          address = "/gw.vpn-school.net/${ip}";
        };
      };

      # A test gateway, not a Gimbal machine: no firewall (it would drop the
      # client's ESP packets and, with no route back, the tunnel's replies),
      # and a route to the VPN addresses so pings through the tunnel come back.
      networking.firewall.enable = false;
      networking.interfaces.eth1.ipv4.routes = [
        { address = "10.98.0.0"; prefixLength = 24; }
      ];
    };

  nodes.client = { config, options, nodes, ... }: {
    imports = [ ../network.nix ];

    options.test.oldLibreswan = lib.mkOption {
      type = lib.types.bool;
      default = true;
    };

    config = {
      networking.networkmanager.enable = true;
      # eth0 is QEMU's own network; NetworkManager runs eth1, the test
      # network, like a wired connection with its DNS set by hand.
      networking.networkmanager.unmanaged = [ "eth0" ];
      networking.useDHCP = false;
      networking.interfaces.eth1.ipv4.addresses = lib.mkVMOverride [ ];
      networking.interfaces.eth1.ipv6.addresses = lib.mkVMOverride [ ];
      networking.networkmanager.ensureProfiles.profiles.wired = {
        connection = { id = "wired"; type = "ethernet"; interface-name = "eth1"; };
        ipv4 = {
          method = "manual";
          address1 = "${config.networking.primaryIPAddress}/24";
          dns = "${nodes.gw.networking.primaryIPAddress};";
          # A default route, so NetworkManager has a connection for VPNs to
          # go over.
          gateway = nodes.gw.networking.primaryIPAddress;
          ignore-auto-dns = true;
        };
        ipv6.method = "disabled";
      };

      services.libreswan.configSetup =
        lib.mkIf config.test.oldLibreswan (lib.mkForce (oldSetup options));

      specialisation.updated.configuration = {
        test.oldLibreswan = lib.mkForce false;
      };
    };
  };

  testScript = { nodes, ... }:
    let
      gwIp = nodes.gw.networking.primaryIPAddress;
      vpn = name: right: ''
        client.succeed(
            "nmcli connection add type vpn con-name ${name} vpn-type libreswan"
            " vpn.data 'aggrmode=yes, esp=aes128-sha2_256, ike=aes128-sha2_256-modp2048, ikev2=never,"
            " leftid=@m10-group, leftxauthusername=tester, pskvalue-flags=0, xauthpassword-flags=0,"
            " right=${right}, rightid=@gw.test'"
            " vpn.secrets 'pskvalue=${groupKey}, xauthpassword=test-password'"
        )
      '';
    in
    ''
      import re

      def pluto_since(cursor):
          return client.succeed(f"journalctl -u ipsec -o cat --after-cursor='{cursor}'")

      def cursor():
          return client.succeed("journalctl -u ipsec -n 0 --show-cursor | sed -n 's/^-- cursor: //p'").strip()

      def pluto_pid():
          return client.succeed("systemctl show -p MainPID --value ipsec").strip()

      def tunnels():
          return int(client.succeed("ip xfrm state | grep -c '^src' || true").strip())

      def esp_packets():
          # Packets counted on the kernel's IPsec tunnels so far.
          out = client.succeed("ip -s xfrm state")
          return sum(int(n) for n in re.findall(r"lifetime current:\s*\d+\(bytes\), (\d+)\(packets\)", out))

      def connected(name):
          client.wait_until_succeeds(
              f"nmcli -g GENERAL.STATE connection show {name} | grep -qx activated", timeout=60
          )
          client.succeed("ip -4 addr | grep -q 'inet 10.98.0.'")

      start_all()
      gw.wait_for_unit("ipsec.service")
      gw.wait_for_unit("dnsmasq.service")
      client.wait_for_unit("NetworkManager.service")
      client.wait_for_unit("ipsec.service")

      with subtest("the network's DNS answers the gateway's name"):
          client.wait_until_succeeds("nmcli -g GENERAL.STATE connection show wired | grep -qx activated", timeout=60)
          client.wait_until_succeeds("grep -qx 'nameserver ${gwIp}' /etc/resolv.conf", timeout=60)
          print(client.succeed("cat /etc/resolv.conf"))
          client.succeed("getent hosts gw.vpn-school.net | grep -q '^${gwIp} '")
          client.fail("getent hosts nope.vpn-school.net")

      ${vpn "by-name" "gw.vpn-school.net"}
      ${vpn "by-ip" gwIp}
      ${vpn "unknown" "nope.vpn-school.net"}

      with subtest("step 0: the old settings fail a gateway name as bogus"):
          client.fail("grep -q dnssec-enable /etc/ipsec.d/01-nixos.conf")
          c = cursor()
          client.fail("nmcli --wait 40 connection up by-name")
          log = pluto_since(c)
          print(log)
          assert re.search(r"failed to resolve 'right=gw\.vpn-school\.net', domain 'gw\.vpn-school\.net' is bogus", log), \
              "pluto did not call the name bogus"
          # getent still resolves it: only pluto's own resolver refuses.
          client.succeed("getent hosts gw.vpn-school.net | grep -q '^${gwIp} '")

      with subtest("HANDOFF-26 step 1: booting starts pluto once and applies nothing"):
          starts = client.succeed("journalctl -u ipsec -b -o cat | grep -c 'Starting Pluto' || true").strip()
          print(f"pluto starts this boot: {starts}")
          assert starts == "1", f"pluto started {starts} times"
          client.wait_for_unit("gimbal-ipsec-apply.service")
          client.succeed("cmp /etc/gimbal/ipsec-wanted /run/gimbal-ipsec/applied")
          client.fail("test -e /run/gimbal-ipsec/pending")

      with subtest("the old settings connect by IP"):
          client.succeed("nmcli --wait 40 connection up by-ip")
          connected("by-ip")
          gw.wait_until_succeeds("journalctl -u ipsec -o cat | grep -q 'ISAKMP SA established'")
          print(f"IPsec tunnels in the kernel while connected: {tunnels()}")

      with subtest("HANDOFF-26 step 2: an update with an IPsec VPN on keeps it"):
          tunnels_before = tunnels()
          pid_before = pluto_pid()
          c = cursor()
          out = client.succeed("/run/current-system/specialisation/updated/bin/switch-to-configuration test 2>&1")
          print(out)
          assert re.search(r"NOT restarting the following changed units:.*ipsec\.service", out), \
              "the switch didn't leave ipsec.service alone"
          client.wait_for_unit("gimbal-ipsec-apply.service")
          print(client.succeed("journalctl -u gimbal-ipsec-apply -b -o cat"))
          client.sleep(20)
          pid_after = pluto_pid()
          print(f"ipsec MainPID before {pid_before}, after {pid_after}")
          assert pid_before == pid_after, "the update restarted pluto"
          state = client.succeed("nmcli -g GENERAL.STATE connection show by-ip || true").strip()
          print(f"by-ip 20 s after the update: '{state}'")
          assert state == "activated"
          n = tunnels()
          print(f"IPsec tunnels in the kernel 20 s after the update: {n}")
          assert n == tunnels_before and n > 0, f"{n} tunnels after, {tunnels_before} before"
          traffic = client.succeed("ipsec trafficstatus")
          print(traffic)
          assert traffic.strip(), "pluto carries no tunnel"
          client.succeed("test -e /run/gimbal-ipsec/pending")
          # Something still goes through the tunnel: the gateway's address is
          # inside the VPN's 0.0.0.0/0, so a ping from the VPN address is
          # encrypted, and the tunnel's packet counters go up.
          before = esp_packets()
          vpn_ip = client.succeed("ip -4 -o addr | grep -o 'inet 10\\.98\\.0\\.[0-9]*' | cut -d' ' -f2").strip()
          client.succeed(f"ping -c 3 -W 2 -I {vpn_ip} ${gwIp}")
          after = esp_packets()
          print(f"tunnel packets before the ping {before}, after {after}")
          assert after >= before + 6, "the ping didn't go through the tunnel"
          print(pluto_since(c))

      with subtest("HANDOFF-26 step 3: switching the VPN off applies the new settings"):
          pid_before = pluto_pid()
          c = cursor()
          client.succeed("nmcli --wait 20 connection down by-ip")
          client.wait_until_succeeds(f"[ \"$(systemctl show -p MainPID --value ipsec)\" != {pid_before} ] && systemctl is-active ipsec", timeout=30)
          client.wait_until_fails("test -e /run/gimbal-ipsec/pending", timeout=30)
          client.wait_until_succeeds("cmp /etc/gimbal/ipsec-wanted /run/gimbal-ipsec/applied", timeout=30)
          print(f"ipsec MainPID before {pid_before}, after {pluto_pid()}")
          log = pluto_since(c)
          assert "DNSSEC support [disabled]" in log, "the new pluto isn't running with dnssec-enable=no"
          print(client.succeed("journalctl -u gimbal-ipsec-apply -b -o cat"))
          print(client.succeed("journalctl -u NetworkManager-dispatcher -b -o cat | tail -20 || true"))

      with subtest("the new settings are in place"):
          conf = client.succeed("cat /etc/ipsec.d/01-nixos.conf")
          print(conf)
          assert "dnssec-enable=no" in conf and "ikev1-policy=accept" in conf
          client.succeed("ipsec status | grep -q 'dnssec-enable=no'")
          client.succeed("journalctl -u ipsec -o cat -b | grep -q 'DNSSEC support \\[disabled\\]'")

      with subtest("the same VPN by name connects"):
          c = cursor()
          client.succeed("nmcli --wait 40 connection up by-name")
          connected("by-name")
          log = pluto_since(c)
          print(log)
          assert "is bogus" not in log
          assert "XAUTH: User tester: Authentication Successful" in log or \
              re.search(r"XAUTH.*[Ss]uccess", log), "no XAUTH success"
          assert "ISAKMP SA established" in log
          client.succeed("nmcli --wait 20 connection down by-name")

      with subtest("a name the DNS server doesn't know fails quickly"):
          c = cursor()
          client.fail("timeout 60 nmcli --wait 40 connection up unknown")
          log = pluto_since(c)
          print(log)
          assert re.search(r"nope\.vpn-school\.net.*(does not exist|has no data|NXDOMAIN)", log, re.I), \
              "pluto's log doesn't say the name doesn't exist"

      with subtest("by IP still works"):
          client.succeed("nmcli --wait 40 connection up by-ip")
          connected("by-ip")
          client.succeed("nmcli --wait 20 connection down by-ip")

      with subtest("HANDOFF-26 step 4: an update with no IPsec VPN on applies at once"):
          client.wait_until_fails("nmcli -t -f TYPE connection show --active | grep -qx vpn", timeout=30)
          pid_before = pluto_pid()
          out = client.succeed("/run/booted-system/bin/switch-to-configuration test 2>&1")
          print(out)
          client.wait_for_unit("ipsec.service")
          pid_back = pluto_pid()
          print(f"ipsec MainPID before {pid_before}, after switching back {pid_back}")
          assert pid_back != pid_before, "switching back didn't restart pluto"
          client.fail("grep -q dnssec-enable /etc/ipsec.d/01-nixos.conf")
          client.fail("test -e /run/gimbal-ipsec/pending")
          client.succeed("cmp /etc/gimbal/ipsec-wanted /run/gimbal-ipsec/applied")
          client.succeed("/run/current-system/specialisation/updated/bin/switch-to-configuration test")
          client.wait_for_unit("ipsec.service")
          pid_again = pluto_pid()
          print(f"ipsec MainPID after updating again {pid_again}")
          assert pid_again != pid_back, "updating again didn't restart pluto"
          client.succeed("grep -q dnssec-enable=no /etc/ipsec.d/01-nixos.conf")
          client.succeed("ipsec status | grep -q 'dnssec-enable=no'")
          client.fail("test -e /run/gimbal-ipsec/pending")

      with subtest("recorded for a later brief: the gateway drops the tunnel"):
          client.succeed("nmcli --wait 40 connection up by-ip")
          connected("by-ip")
          print(f"IPsec tunnels while connected: {tunnels()}")
          c = cursor()
          print(gw.succeed("ipsec down fitlike 2>&1 || ipsec whack --name fitlike --down 2>&1 || true"))
          client.sleep(20)
          state = client.succeed("nmcli -g GENERAL.STATE connection show by-ip || true").strip()
          print(f"by-ip 20 s after the gateway dropped it: '{state or 'not active'}'")
          print(f"IPsec tunnels in the kernel: {tunnels()}")
          print(pluto_since(c))
          print(client.succeed("journalctl -u NetworkManager -b -o cat | grep \"verb '\" | tail -10 || true"))
          client.succeed("nmcli --wait 20 connection down by-ip || true")
    '';
}

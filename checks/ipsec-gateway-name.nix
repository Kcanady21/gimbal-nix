# HANDOFF-15: IPsec VPNs typed in with a gateway name. Run with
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

      networking.firewall.allowedUDPPorts = [ 53 500 4500 ];
      networking.firewall.allowedTCPPorts = [ 53 ];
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

      with subtest("the old settings connect by IP"):
          client.succeed("nmcli --wait 40 connection up by-ip")
          connected("by-ip")
          gw.wait_until_succeeds("journalctl -u ipsec -o cat | grep -q 'ISAKMP SA established'")
          print("IPsec tunnels in the kernel while connected: "
                + client.succeed("ip xfrm state | grep -c '^src' || true").strip())

      with subtest("updating with an IPsec VPN on"):
          pid_before = client.succeed("systemctl show -p MainPID --value ipsec").strip()
          c = cursor()
          client.succeed("/run/current-system/specialisation/updated/bin/switch-to-configuration test")
          client.wait_for_unit("ipsec.service")
          pid_after = client.succeed("systemctl show -p MainPID --value ipsec").strip()
          print(f"ipsec MainPID before {pid_before}, after {pid_after}")
          assert pid_before != pid_after, "the update didn't restart ipsec.service"
          client.sleep(20)
          state = client.succeed("nmcli -g GENERAL.STATE connection show by-ip || true").strip()
          print(f"by-ip 20 s after the update: '{state or 'not active'}'")
          print(client.succeed("nmcli -f NAME,TYPE,STATE connection show --active"))
          print(pluto_since(c))
          # What NetworkManager shows against what the kernel carries: the
          # restart deletes the tunnel and nothing brings it back, while
          # NetworkManager still says "activated" (seen Dec 19). Recorded,
          # not asserted: the fix for it is its own change.
          tunnels = client.succeed("ip xfrm state | grep -c '^src' || true").strip()
          print(f"IPsec tunnels in the kernel 20 s after the update: {tunnels}")
          print(client.succeed("ipsec trafficstatus || true"))
          client.succeed("nmcli --wait 20 connection down by-ip || true")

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
    '';
}

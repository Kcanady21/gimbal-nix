# VPNs for Gimbal Manager's Settings → Network (M10). NetworkManager's
# plugins for the kinds the page adds: OpenVPN, IPsec through libreswan
# (IKEv1 and IKEv2) and OpenConnect (Cisco AnyConnect, Fortinet SSL,
# GlobalProtect). WireGuard is built into NetworkManager. Not strongSwan's
# plugin (IKEv2 only; libreswan covers IKEv2), not L2TP, not vpnc (removed
# from nixpkgs).
#
# libreswan 5 drops IKEv1 unless told otherwise. Many school and work
# gateways still use IKEv1 aggressive mode with a group key and XAuth (Kyle's
# FIT VPN does), so it's accepted here (NE2).
#
# pluto looks up a gateway's name (right=vpn.school.edu) with its own
# DNSSEC-validating resolver, not the system's. On networks whose DNS server
# drops DNSSEC signatures (many home routers, hotels, cafés) it then calls
# every name "bogus", signed or not, and the VPN never connects
# (HANDOFF-15). With validation off it asks the same DNS servers as the rest
# of the system, as Gimbal OS's other VPN kinds and the browser already do.
# The gateway still has to prove itself in IKE before anything is sent
# through it. To turn validation back on, set
# services.libreswan.configSetup with lib.mkForce.
#
# An update never restarts pluto while an IPsec VPN is on (HANDOFF-26).
# NetworkManager's libreswan plugin doesn't notice pluto going away: the
# tunnel is gone, the panel still says Connected and nothing goes through.
# So the switch leaves ipsec.service alone, and gimbal-ipsec-apply restarts
# it once no IPsec VPN is on: right after the update if none is, otherwise
# the moment the last one is switched off. New settings and new libreswan
# versions apply then, with no password asked.
{ config, options, pkgs, lib, ... }:
let
  # What pluto should be running: its settings file and its package. The
  # ipsec unit copies it to /run/gimbal-ipsec/applied whenever pluto starts.
  ipsecWanted = pkgs.writeText "gimbal-ipsec-wanted" ''
    ${config.environment.etc."ipsec.d/01-nixos.conf".source} ${pkgs.libreswan}
  '';

  ipsecApply = pkgs.writeShellApplication {
    name = "gimbal-ipsec-apply";
    runtimeInputs = [
      config.networking.networkmanager.package
      pkgs.libreswan
      pkgs.coreutils
      config.systemd.package
    ];
    text = ''
      run=/run/gimbal-ipsec
      mkdir -p "$run"

      if ! systemctl is-active --quiet ipsec.service; then
        rm -f "$run/pending"
        exit 0
      fi
      wanted=$(cat /etc/gimbal/ipsec-wanted 2>/dev/null || true)
      applied=$(cat "$run/applied" 2>/dev/null || true)
      if [ -n "$wanted" ] && [ "$wanted" = "$applied" ]; then
        rm -f "$run/pending"
        exit 0
      fi

      # An IPsec VPN is on (or being switched on) in NetworkManager, or pluto
      # carries a tunnel someone started another way.
      vpn_on() {
        local active uuid type state
        if active=$(nmcli -t -f UUID,TYPE,STATE connection show --active 2>/dev/null); then
          while IFS=: read -r uuid type state; do
            [ "$type" = vpn ] || continue
            case "$state" in activating|activated) ;; *) continue ;; esac
            if [ "$(nmcli -g vpn.service-type connection show "$uuid" 2>/dev/null || true)" \
                = org.freedesktop.NetworkManager.libreswan ]; then
              return 0
            fi
          done <<< "$active"
        fi
        [ -n "$(ipsec trafficstatus 2>/dev/null || true)" ]
      }

      if vpn_on; then
        echo "$wanted" > "$run/pending"
        echo "IPsec VPN on: new IPsec settings wait until it's switched off"
        exit 0
      fi

      if systemctl restart ipsec.service; then
        rm -f "$run/pending"
        echo "No IPsec VPN on: restarted IPsec with the new settings"
      else
        echo "Couldn't restart IPsec; the new settings apply at the next restart"
      fi
      exit 0
    '';
  };
in
{
  networking.networkmanager.plugins = with pkgs; [
    networkmanager-openvpn
    networkmanager-libreswan
    networkmanager-openconnect
  ];

  # NetworkManager's libreswan plugin talks to a running pluto (it doesn't
  # start one: "Pluto is not running", seen in the build VM) and writes each
  # connection's secrets to /etc/ipsec.d, which the module's ipsec.secrets
  # includes. NixOS's own defaults, plus IKEv1.
  services.libreswan = {
    enable = true;
    configSetup = options.services.libreswan.configSetup.default + ''
      ikev1-policy=accept
      dnssec-enable=no
    '';
  };

  systemd.services.ipsec = {
    restartIfChanged = false;
    postStart = ''
      ${pkgs.coreutils}/bin/install -D -m 644 /etc/gimbal/ipsec-wanted /run/gimbal-ipsec/applied
    '';
  };
  environment.etc."gimbal/ipsec-wanted".source = ipsecWanted;

  systemd.services.gimbal-ipsec-apply = {
    description = "Apply new IPsec settings once no IPsec VPN is on";
    wantedBy = [ "multi-user.target" ];
    after = [ "ipsec.service" "NetworkManager.service" ];
    restartTriggers = [ ipsecWanted ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = lib.getExe ipsecApply;
    };
  };

  # A VPN going off may be the last IPsec one: try again then.
  networking.networkmanager.dispatcherScripts = [{
    type = "basic";
    source = pkgs.writeShellScript "gimbal-ipsec-apply-on-vpn-down" ''
      [ "$2" = vpn-down ] || exit 0
      [ -e /run/gimbal-ipsec/pending ] || exit 0
      ${config.systemd.package}/bin/systemctl restart --no-block gimbal-ipsec-apply.service
    '';
  }];
}

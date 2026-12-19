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
{ options, pkgs, lib, ... }:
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
}

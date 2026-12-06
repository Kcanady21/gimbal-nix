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
    '';
  };
}

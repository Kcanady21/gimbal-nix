# Gimbal Manager's Settings → Firewall (gimbal-manager-prompts/M26-firewall.md).
#
# The firewall is firewalld (FW2), so a network can be a home network:
# - the default zone, `nixos-fw-default`, is every network: what NixOS's
#   modules open (SSH, mDNS, Sharing, Steam…) plus the person's "every
#   network" openings;
# - `gimbal-home` is all of that plus the "home networks only" openings.
#   NetworkManager puts a connection in it when its `connection.zone` is
#   `gimbal-home`, which Gimbal Manager sets as the person (no root; build
#   VM, m26-logs).
# firewalld on NixOS needs nftables underneath.
#
# gimbald writes firewall.json beside configuration.nix (SetFirewall), and
# mkInstalledSystem passes its path as `firewallFile`:
#   {"version":1,"openings":[{"name":"KDE Connect","tcp":[[1714,1764]],
#    "udp":[[1714,1764]],"where":"home"}]}
#
# /etc/gimbal/firewall-open.json lists what Gimbal's own modules opened,
# by module, for the page (firewalld won't tell the person without a
# password); this file's own openings are left out.
{ config, lib, options, firewallFile ? null, ... }:
let
  chosen =
    if firewallFile != null && builtins.pathExists firewallFile
    then builtins.fromJSON (builtins.readFile firewallFile)
    else { };
  openings = chosen.openings or [ ];
  at = place: builtins.filter (o: (o."where" or "home") == place) openings;
  ranges = proto: os: lib.concatMap (o: o.${proto} or [ ]) os;
  asRange = r: { from = builtins.elemAt r 0; to = builtins.elemAt r 1; };
  zonePorts = proto: os: map (r: { protocol = proto; port = asRange r; }) (ranges proto os);

  self = toString ./firewall.nix;
  defs = opt:
    builtins.filter (d: d.file != self && d.value != [ ])
      options.networking.firewall.${opt}.definitionsWithLocations;
  entries = lib.concatMap
    (spec: map (d: { module = d.file; inherit (spec) proto; ranges = map spec.conv d.value; }) (defs spec.opt))
    [
      { opt = "allowedTCPPorts"; proto = "tcp"; conv = p: [ p p ]; }
      { opt = "allowedTCPPortRanges"; proto = "tcp"; conv = r: [ r.from r.to ]; }
      { opt = "allowedUDPPorts"; proto = "udp"; conv = p: [ p p ]; }
      { opt = "allowedUDPPortRanges"; proto = "udp"; conv = r: [ r.from r.to ]; }
    ];
  of = m: proto: lib.concatMap (e: e.ranges) (builtins.filter (e: e.module == m && e.proto == proto) entries);
  opened = map (m: { module = m; tcp = of m "tcp"; udp = of m "udp"; })
    (lib.unique (map (e: e.module) entries));
  default = config.services.firewalld.zones.nixos-fw-default;
  # The default zone's ports from NixOS's own options (as
  # firewall-firewalld.nix builds them): its `ports` read back are already
  # "from-to" text, which the option's type won't take again (build VM).
  fw = config.networking.firewall;
  everyPorts = proto: map (port: { protocol = proto; inherit port; })
    (fw."allowed${proto'.${proto}}Ports" ++ fw."allowed${proto'.${proto}}PortRanges");
  proto' = { tcp = "TCP"; udp = "UDP"; };
  home = config.gimbal.firewall.homePorts;
in
{
  # Ports a Gimbal module opens on home networks only (M29: the Syncthing
  # recipe), as plain port numbers.
  options.gimbal.firewall.homePorts = {
    tcp = lib.mkOption { type = lib.types.listOf lib.types.port; default = [ ]; };
    udp = lib.mkOption { type = lib.types.listOf lib.types.port; default = [ ]; };
  };

  config = {
  networking.nftables.enable = true;
  services.firewalld.enable = true;

  networking.firewall.allowedTCPPortRanges = map asRange (ranges "tcp" (at "everywhere"));
  networking.firewall.allowedUDPPortRanges = map asRange (ranges "udp" (at "everywhere"));

  services.firewalld.zones.gimbal-home = {
    short = "Home";
    description = "Gimbal's home networks: what's open on every network, plus the home-only openings from Settings → Firewall.";
    inherit (default) target icmpBlockInversion icmpBlocks;
    ports = everyPorts "tcp" ++ everyPorts "udp"
      ++ zonePorts "tcp" (at "home") ++ zonePorts "udp" (at "home")
      ++ map (p: { protocol = "tcp"; port = p; }) home.tcp
      ++ map (p: { protocol = "udp"; port = p; }) home.udp;
  };

  environment.etc."gimbal/firewall-open.json".text = builtins.toJSON { inherit opened; };
  };
}

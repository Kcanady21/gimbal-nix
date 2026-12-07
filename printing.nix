# Printing on every Gimbal computer (moved from laptop.nix, where it already
# applied to every profile). Gimbal Manager's Settings → Printers (M13)
# shows and changes it.
#
# - Driverless IPP printing: CUPS, cups-browsed for DNS-SD discovery (it
#   adds network printers by itself) and Avahi with mDNS name resolution.
#   The firewall is opened only for mDNS (avahi.openFirewall = UDP 5353);
#   CUPS keeps its default closed firewall.
# - NixOS's printing module brings cups-pk-helper, which Settings → Printers
#   uses to add, remove and pause printers, with its polkit rule: members of
#   wheel do that without a password, others need an administrator's.
# - ipp-usb: a USB printer that prints driverless (IPP over USB) works like
#   a network one (M13 PR5).
{ ... }:
{
  services.printing = {
    enable = true;
    browsed.enable = true;
    openFirewall = false;
  };
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };
  services.ipp-usb.enable = true;
}

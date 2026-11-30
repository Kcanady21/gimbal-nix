# Handoff 07 L7: map a detected Framework 13 generation to its
# nixos-hardware module.
#
# nixos-hardware does not encode DMI strings: it exposes one module per
# generation and expects the caller to choose. This attrset is the single
# place that names them. The installer records the chosen key in the generated
# flake.nix (see installer/install.sh); an existing install that passes just
# a path to mkInstalledSystem gets no module at all.
#
# DMI Type-1 product_version is a board revision code (A7/A8/76/...), not a
# generation discriminator, so selection deliberately keys on sys_vendor +
# product_name only.
{ nixosHardware }:
{
  "framework-11th-gen-intel" = nixosHardware.nixosModules.framework-11th-gen-intel;
  "framework-12th-gen-intel" = nixosHardware.nixosModules.framework-12th-gen-intel;
  "framework-13th-gen-intel" = nixosHardware.nixosModules.framework-13th-gen-intel;
  "framework-intel-core-ultra-series1" = nixosHardware.nixosModules.framework-intel-core-ultra-series1;
  "framework-intel-core-ultra-series3" = nixosHardware.nixosModules.framework-intel-core-ultra-series3;
  "framework-13-7040-amd" = nixosHardware.nixosModules.framework-13-7040-amd;
  "framework-amd-ai-300-series" = nixosHardware.nixosModules.framework-amd-ai-300-series;
}

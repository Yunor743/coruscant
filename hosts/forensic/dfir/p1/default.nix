# Batch 1 of custom DFIR derivations for the forensic host.
# Consumed by hosts/forensic/system/dfir.nix.
{ pkgs }:
{
  hayabusa = pkgs.callPackage ./hayabusa.nix { };
  kunai = pkgs.callPackage ./kunai.nix { };
  eztools = pkgs.callPackage ./eztools.nix { };
  yara-forge-rules = pkgs.callPackage ./yara-forge-rules.nix { };
  sigma-rules = pkgs.callPackage ./sigma-rules.nix { };
}

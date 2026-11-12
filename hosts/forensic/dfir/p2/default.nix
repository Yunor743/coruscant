{ pkgs }:

{
  plaso = pkgs.callPackage ./plaso.nix { };
  dissect = pkgs.callPackage ./dissect.nix { };
  zircolite = pkgs.callPackage ./zircolite.nix { };
  logstotal = pkgs.callPackage ./logstotal.nix { };
  splunk4dfir = pkgs.callPackage ./splunk4dfir.nix { };
  rea = pkgs.callPackage ./rea.nix { };
  analyzemft = pkgs.callPackage ./analyzemft.nix { };
  ileapp = pkgs.callPackage ./ileapp.nix { };
  aleapp = pkgs.callPackage ./aleapp.nix { };
  rleapp = pkgs.callPackage ./rleapp.nix { };
  adtimeline = pkgs.callPackage ./adtimeline.nix { };
  peepdf = pkgs.callPackage ./peepdf.nix { };
  pdfid = pkgs.callPackage ./pdfid.nix { };
}

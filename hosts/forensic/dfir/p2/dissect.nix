{
  lib,
  python312,
  python312Packages,
}:

let
  pyenv = python312.withPackages (
    ps: with ps; [
      dissect-target
      dissect-ntfs
      dissect-regf
      dissect-eventlog
      dissect-executable
      dissect-evidence
      dissect-util
      dissect-shellitem
      dissect-sql
      dissect-xfs
      dissect-extfs
      dissect-fat
      dissect-fve
      dissect-esedb
      dissect-etl
      dissect-vmfs
      dissect-volume
      dissect-cim
      dissect-squashfs
      dissect-ole
      dissect-apfs
      dissect-archive
      dissect-btrfs
      dissect-clfs
      dissect-cobaltstrike
      dissect-cramfs
      dissect-cstruct
      dissect-database
      dissect-ffs
      dissect-hypervisor
      dissect-jffs
      dissect-qnxfs
      dissect-thumbcache
    ]
  );
in
pyenv.overrideAttrs (old: {
  name = "dissect-env";
  meta = {
    description = "Dissect framework: target-query, target-shell and the full set of dissect file format parsers";
    license = with lib.licenses; [
      asl20
      mit
    ];
    mainProgram = "target-query";
  };
})

{
  config,
  nixpkgs,
  system,
  pkgs,
  lib,
  ...
}: let
  # Integration report generator: reads tools.tsv (name/category/binary/probe)
  dfir-inventory = pkgs.writeShellApplication {
    name = "dfir-inventory";
    runtimeInputs = with pkgs; [ coreutils gnugrep gawk ];
    text = ''
      TOOL_TSV="${./dfir/tools.tsv}"
      printf '# DFIR tool inventory\n\n'
      printf '| Tool | Category | Status | Version | Binary |\n'
      printf "|---|---|---|---|---|\n"
      fail=0
      while IFS=$'\t' read -r name category binary probe; do
        case "$name" in "#"*) continue ;; "") continue ;; esac
        version="$(eval "$probe" 2>&1 | head -1)"
        if [ -n "$version" ] && ! [ "$version" = "not found" ]; then
          status="OK"
        else
          status="FAIL"
          fail=1
          version="-"
        fi
        printf "| %s | %s | %s | %s | %s |\n" "$name" "$category" "$status" "$version" "$binary"
      done < "$TOOL_TSV"
      exit "$fail"
    '';
  };
in {
  environment.systemPackages =
    (with pkgs; [
      # DFIR core (starter set; the full list lands with hosts/forensic/dfir/*)
      sleuthkit
      volatility3
      yara
      exiftool
      binwalk
      radare2
      typst
    ])
    ++ [ dfir-inventory ];
}

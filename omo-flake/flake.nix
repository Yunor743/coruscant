# omo (oh-my-openagent) — binaire natif standalone sur NixOS.
#
# Utilisation :
#   nix run ~/omo-flake#                  # lance omo
#   nix build ~/omo-flake#omo             # construit le paquet
#   nix profile install ~/omo-flake#omo   # installe `omo` dans le PATH
#
# Mise à jour de version :
#   1. changer `version` ci-dessous
#   2. récupérer les hash dans le SHA256SUMS de la release, puis :
#      nix hash to-sri --type sha256 <hash-hex>
#
# IMPORTANT : le binaire est un exécutable Bun `--compile` (payload JS appendé
# après l'ELF et détecté à l'exécution). strip (fixupPhase) SUPPRIME ce
# payload, et le binaire retombe alors en mode « bun CLI » nu. On n'applique
# donc que `patchelf --set-interpreter` (sûr, validé empiriquement) et on
# désactive fixup/strip. Les sous-processus (engine daemon, doctor) ré-exécutent
# le binaire via /proc/self/exe, donc l'invocation directe `ld.so binaire`
# ne suffit pas — il faut un vrai interpréteur ELF.
#
# NB : omo envoie de la télémétrie anonyme (PostHog, US).
#      Désactivation : DO_NOT_TRACK=1 ou OMO_DISABLE_TELEMETRY=1.
#      La fonction « computer use » lance un moteur auxiliaire dynamiquement
#      lié qui, lui, exige programs.nix-ld (activé au niveau du système).
{
  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs =
    { self, nixpkgs }:
    let
      version = "5.1.69";
      baseUrl = "https://github.com/code-yeongyu/oh-my-openagent/releases/download/v${version}";

      # hash vérifiés contre le SHA256SUMS officiel de la release
      assets = {
        x86_64-linux = {
          asset = "omo-linux-x64";
          hash = "sha256-OnSrphPPAudABzswIXHA+52RVfX/YGn5G+ojly/6FEQ=";
          setLoader = true;
        };
        aarch64-linux = {
          asset = "omo-linux-arm64";
          hash = "sha256-FAyOck7AoAoB1E8LPGK6HRdvj2lMzHUCXxaT75dD30g=";
          setLoader = true;
        };
        x86_64-darwin = {
          asset = "omo-darwin-x64";
          hash = "sha256-MGwPZnDQcvarOuKcknuo9gjU88KeEIKAubKpw8ZyoDE=";
          setLoader = false;
        };
        aarch64-darwin = {
          asset = "omo-darwin-arm64";
          hash = "sha256-ocFJ6XCT+jkli0tV1mixhHq2hgPoFrYjZlayrB4UC70=";
          setLoader = false;
        };
      };
      eachSystem = nixpkgs.lib.genAttrs (builtins.attrNames assets);
    in
    {
      packages = eachSystem (
        system:
        let
          inherit (nixpkgs) lib;
          pkgs = nixpkgs.legacyPackages.${system};
          a = assets.${system};
        in
        {
          omo = pkgs.stdenvNoCC.mkDerivation {
            pname = "omo";
            inherit version;

            src = pkgs.fetchurl {
              url = "${baseUrl}/${a.asset}";
              hash = a.hash;
            };

            dontUnpack = true;
            # NE PAS strip / patchelf-iser automatiquement : cela détruit le
            # payload Bun compilé (le binaire retombe en « bun CLI »).
            dontFixup = true;
            preferLocalBuild = true;

            nativeBuildInputs = lib.optionals a.setLoader [ pkgs.patchelf ];

            installPhase =
              ''
                runHook preInstall
                install -Dm755 "$src" "$out/bin/omo"
              ''
              + lib.optionalString a.setLoader ''
                patchelf --set-interpreter "${pkgs.glibc}/lib/ld-linux-x86-64.so.2" "$out/bin/omo"
              ''
              + ''
                runHook postInstall
              '';

            meta = {
              description = "OmO — agent harness pour opencode (build natif standalone)";
              homepage = "https://github.com/code-yeongyu/oh-my-openagent";
              mainProgram = "omo";
              platforms = builtins.attrNames assets;
              sourceProvenance = with lib.sourceTypes; [ binaryNativeCode ];
            };
          };
          default = self.packages.${system}.omo;
        }
      );

      apps = eachSystem (system: {
        default = {
          type = "app";
          program = "${self.packages.${system}.default}/bin/omo";
        };
      });
    };
}

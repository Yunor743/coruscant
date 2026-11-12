{
  lib,
  fetchFromGitHub,
  writeShellApplication,
  docker,
  coreutils,
}:

let
  src = fetchFromGitHub {
    owner = "mf1d3l";
    repo = "Splunk4DFIR";
    rev = "214dc95442eeb63df68ad77b2dc4c38a3b268b6b";
    hash = "sha256-H0q7FeC/EhiNx4AxNsKQCf3kA3h956LRv2PM8tKjV7g=";
  };
in
writeShellApplication {
  name = "splunk4dfir";
  runtimeInputs = [ docker coreutils ];

  text = ''
    SPLUNK4DFIR_SRC="${src}"

    usage() {
      cat <<'EOF'
    splunk4dfir - spin up a Splunk instance in Docker to browse DFIR logs

    Usage:
      splunk4dfir <artifacts-dir> [container-name]
        Copies <artifacts-dir> contents into the app's artifacts/ tree,
        builds the splunk4dfir image and runs the container.
      splunk4dfir --help
        Show this help.

    After startup, browse http://127.0.0.1:8000/en-US/app/Splunk4DFIR/search
    (default Splunk password: changeme, see the project README).
    EOF
    }

    case "''${1:-}" in
      ""|"-h"|"--help"|"help") usage; exit 0 ;;
    esac

    artifacts_dir="$(readlink -f "$1")"
    name="''${2:-splunk4dfir}"
    work="$(mktemp -d)"
    trap 'rm -rf "$work"' EXIT
    cp -r "$SPLUNK4DFIR_SRC"/. "$work/"
    mkdir -p "$work/artifacts"
    cp -r "$artifacts_dir"/. "$work/artifacts/"

    cd "$work"
    docker build -t splunk4dfir .
    exec docker run --name "$name" \
      -e SPLUNK_START_ARGS=--accept-license \
      -e SPLUNK_GENERAL_TERMS=--accept-sgt-current-at-splunk-com \
      -e SPLUNK_PASSWORD=changeme \
      -e SPLUNK_APPS_URL="/mnt/resources/sankey-diagram-custom-visualization_130.tgz" \
      -p 8000:8000 -p 8089:8089 \
      -v "$work/artifacts:/mnt/artifacts" \
      -v "$work/resources:/mnt/resources" \
      splunk4dfir:latest start
  '';

  meta = {
    description = "Splunk4DFIR: spin up a Splunk docker instance with DFIR dashboards and sigma savedsearches";
    license = lib.licenses.mit;
    mainProgram = "splunk4dfir";
  };
}

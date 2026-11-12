{
  config,
  inputs,
  nixpkgs,
  system,
  ...
}: {
  imports = [
    ./system
  ];

  # DFIR tooling ships with unknown/proprietary licenses (e.g. volatility3,
  # some Eric Zimmerman tools). This is a dedicated forensic workstation image.
  nixpkgs.config.allowUnfree = true;

  nixpkgs.overlays = [ inputs.llm-agents.overlays.shared-nixpkgs ];

  home-manager = {
    extraSpecialArgs = {inherit inputs system;};
    users = {
      root = import ./home/root;
    };
  };

  system.stateVersion = "25.05";

}

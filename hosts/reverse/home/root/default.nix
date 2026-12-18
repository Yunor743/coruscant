{
  pkgs,
  inputs,
  system,
  ...
}: {
  home.stateVersion = "26.05";

  # opencode (+ the `oc` short name), wired to --model / --api-key.
  imports = [ ../../../common/opencode-home.nix ];

  home.packages = with pkgs; [
    radare2
    neovim
  ] ++ [
    inputs.llm-agents.packages.${system}.oh-my-opencode
  ];

  home.file = {
    ".config/opencode" = {
      source = dotfiles/opencode;
      recursive = true;
    };
    ".bash_profile".source = dotfiles/bash_profile;
  };

  home.sessionVariables = {
    EDITOR = "nvim";
  };
}

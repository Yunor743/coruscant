{
  pkgs,
  inputs,
  system,
  ...
}: {
  home.stateVersion = "26.05";

  home.packages = with pkgs; [
    opencode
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
    # DFIR command history (exegol history.d style): example commands per
    # tool, seeded into the interactive shell history on first login.
    ".config/dfir-history.d" = {
      source = ./dotfiles/history.d;
      recursive = true;
    };
  };

  home.sessionVariables = {
    EDITOR = "nvim";
  };
}

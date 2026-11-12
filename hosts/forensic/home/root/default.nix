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

  # zsh as the login shell (exegol-style workflow)
  programs.zsh = {
    enable = true;
    autosuggestion.enable = true;
    syntaxHighlighting.enable = true;
    history = {
      size = 1000000;
      save = 1000000;
      ignoreDups = true;
      share = true;
      extended = true;
    };
    initExtra = ''
      # Start in the case directory
      [[ -d /shared ]] && cd /shared

      # Seed the DFIR command history (exegol history.d style): each file in
      # ~/.config/dfir-history.d holds example commands for one tool; skip
      # lines already present in the history file.
      HISTFILE="$HOME/.zsh_history"
      if [ -d "$HOME/.config/dfir-history.d" ]; then
        touch "$HISTFILE"
        for f in "$HOME"/.config/dfir-history.d/*(N); do
          while IFS= read -r line; do
            [ -z "$line" ] && continue
            grep -qxF -- "$line" "$HISTFILE" || printf '%s\\n' "$line" >> "$HISTFILE"
          done < "$f"
        done
      fi

      # Launch the herdr multiplexer only on real interactive logins (TTY);
      # never in one-shot commands, scripts or agent shells.
      SETUP_FILE="/tmp/stage-setup-done"
      if [[ -t 0 && ! -f "$SETUP_FILE" ]]; then
        herdr integration install opencode
        npx -y skills add ogulcancelik/herdr --skill herdr -y -g &&
          touch "$SETUP_FILE"
      fi
      [[ -t 0 ]] && herdr
    '';
  };

  # fzf History Search: Ctrl-R over the seeded DFIR history
  programs.fzf = {
    enable = true;
    enableZshIntegration = true;
  };
}

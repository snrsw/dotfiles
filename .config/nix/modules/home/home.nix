{ config, pkgs, lib, username, ... }:

let
  claudePluginsOfficial = pkgs.fetchFromGitHub {
    owner = "anthropics";
    repo = "claude-plugins-official";
    rev = "205b6e0b30366a969412d9aab7b99bea99d58db1";
    sha256 = "1qyxyrhxrqaybww0zyxvnzzg0khz7q4wg0s0585ys15ljkjlw9nj";
  };
  # Matt Pocock's skills collection (skills.sh/mattpocock/skills). Hoisted here
  # because more than one skill below is taken from the same pinned checkout.
  mattpocockSkills = pkgs.fetchFromGitHub {
    owner = "mattpocock";
    repo = "skills";
    rev = "5b15a47f2d7150f545fbcacbfe381787fc0230dc";
    sha256 = "0n9swpmvvrkzwh4yx2ya63hyr0knvpsqzrahmj3rc0vasfi01w0l";
  };

  # ./.claude/skills is the single source for both agents, but they discover
  # skills differently. Claude Code reads the whole tree, so ".claude/skills"
  # below can stay recursive. Codex scans ~/.agents/skills and does NOT follow a
  # symlinked SKILL.md — and `recursive = true` produces exactly that (a real
  # directory holding one symlink per file), so every skill was invisible to it.
  # Linking each skill directory as a unit is what Codex does follow.
  # Verified on codex-cli 0.151.0 with `codex debug prompt-input`, which renders
  # the model-visible prompt: before, only a single whole-directory link
  # appeared; after, all of these do.
  ownSkillNames = builtins.attrNames (
    lib.filterAttrs (_name: type: type == "directory") (builtins.readDir ./.claude/skills)
  );

  agentsSkillLinks = lib.listToAttrs (
    map (
      name:
      lib.nameValuePair ".agents/skills/${name}" {
        source = ./.claude/skills + "/${name}";
      }
    ) ownSkillNames
  );

  # Codex has no equivalent of ~/.claude/rules, which Claude Code loads on its
  # own. AGENTS.md is the one instruction file Codex does read, so the rules are
  # concatenated onto CLAUDE.md there. Keeping the rules as separate files (not
  # inlined into CLAUDE.md) preserves the split Claude Code relies on.
  #
  # Git does not track empty directories, so .claude/rules disappears from the
  # repository whenever the last rule is deleted. Guard the read: an unguarded
  # readDir aborts evaluation with "Path '.claude/rules' does not exist" on
  # every clone that lacks the directory.
  codexRuleNames =
    if builtins.pathExists ./.claude/rules then
      builtins.attrNames (
        lib.filterAttrs (name: type: type == "regular" && lib.hasSuffix ".md" name) (
          builtins.readDir ./.claude/rules
        )
      )
    else
      [ ];

  codexAgentsMd = pkgs.writeText "AGENTS.md" (
    lib.concatStringsSep "\n\n" (
      [ (builtins.readFile ./.claude/CLAUDE.md) ]
      ++ map (name: builtins.readFile (./.claude/rules + "/${name}")) codexRuleNames
    )
  );
in

{
  # Platform-neutral half of the configuration. Anything that differs per OS —
  # home directory, casks, GUI packaging, clipboard, container runtime — lives in
  # darwin.nix or linux.nix, which the flake picks by system.

  # Home Manager needs a bit of information about you and the paths it should
  # manage.
  home.username = username;

  # This value determines the Home Manager release that your configuration is
  # compatible with. This helps avoid breakage when a new Home Manager release
  # introduces backwards incompatible changes.
  #
  # You should not change this value, even if you update Home Manager. If you do
  # want to update the value, then make sure to first check the Home Manager
  # release notes.
  home.stateVersion = "25.11"; # Please read the comment before changing.

  # The home.packages option allows you to install Nix packages into your
  # environment.
  home.packages = with pkgs; [
    # # Adds the 'hello' command to your environment. It prints a friendly
    # # "Hello, world!" when run.
    # pkgs.hello
    # Essentials
    curl
    tmux
    # herdr: multiplexer that runs several coding agents from one terminal
    herdr
    # vscode is installed by programs.vscode below, not listed here: on Linux
    # that package is nixGL-wrapped, and a second unwrapped copy would collide
    # on bin/code.
    llm-agents.codex
    # antigravity-cli: Google Antigravity's terminal agent, run as `agy`.
    llm-agents.antigravity-cli
    claude-code-minimal
    # VCS
    ghq
    git-secrets
    git-wt
    roots
    prv
    agnt
    # Altenatives
    bat
    eza
    # Search
    fzf
    duckdb
    # ast-grep: tree-sitter structural search. The pr-change-map skill uses it as
    # its default analysis backend and finds it on PATH; without it that skill
    # falls back to grep, which conflates same-named symbols across scopes.
    ast-grep
    # Shell plugins
    oh-my-posh
    # Container (the runtime itself is platform-specific — see darwin.nix / linux.nix)
    k9s
    # Cloud
    awscli2
    # aws-sso-profiles: one ~/.aws/config profile per SSO account × role.
    (writeShellApplication {
      name = "aws-sso-profiles";
      runtimeInputs = [ awscli2 jq coreutils gnused gawk findutils ];
      text = builtins.readFile ./scripts/aws-sso-profiles.sh;
    })
    # eks-kube-contexts: one kubeconfig context per EKS cluster × AWS profile.
    # kubectl comes from orbstack on darwin and from linux.nix on linux; the
    # nixpkgs copy here only backs this script and is not added to PATH.
    (writeShellApplication {
      name = "eks-kube-contexts";
      runtimeInputs = [ awscli2 kubectl coreutils gnugrep ];
      text = builtins.readFile ./scripts/eks-kube-contexts.sh;
    })
    google-cloud-sdk
    # azure-cli
    argo-workflows
    newrelic-cli
    # Neovim
    ripgrep
    fd
    stylua
    nil
    # # It is sometimes useful to fine-tune packages, for example, by applying
    # # overrides. You can do that directly here, just don't forget the
    # # parentheses. Maybe you want to install Nerd Fonts with a limited number of
    # # fonts?
    # (pkgs.nerdfonts.override { fonts = [ "FantasqueSansMono" ]; })
    # (nerdfonts.override { fonts = [ "JetBrainsMono" ]; })
    udev-gothic-nf

    # # You can also create simple shell scripts directly inside your
    # # configuration. For example, this adds a command 'my-hello' to your
    # # environment:
    # (pkgs.writeShellScriptBin "my-hello" ''
    #   echo "Hello, ${config.home.username}!"
    # '')
  ];

  # Home Manager is pretty good at managing dotfiles. The primary way to manage
  # plain files is through 'home.file'.
  # agentsSkillLinks adds one ~/.agents/skills/<skill> entry per skill.
  home.file = agentsSkillLinks // {
    # # Building this configuration will create a copy of 'dotfiles/screenrc' in
    # # the Nix store. Activating the configuration will then make '~/.screenrc' a
    # # symlink to the Nix store copy.
    # ".screenrc".source = dotfiles/screenrc;

    # # You can also set the file content immediately.
    # ".gradle/gradle.properties".text = ''
    #   org.gradle.console=verbose
    #   org.gradle.daemon.idletimeout=3600000
    # '';

    ".claude/CLAUDE.md".source = ./.claude/CLAUDE.md;
    # settings.json is intentionally NOT symlinked here — see the
    # claudeSettingsWritable activation below, which installs a writable copy so
    # interactive toggles like `/effort` can persist.
    # CLAUDE.md plus ~/.claude/rules/*.md — see codexAgentsMd above.
    ".codex/AGENTS.md".source = codexAgentsMd;
    ".claude/skills" = {
      source = ./.claude/skills;
      recursive = true;
    };
    ".claude/workflows" = {
      source = ./.claude/workflows;
      recursive = true;
    };
    ".claude/agents" = {
      source = ./.claude/agents;
      recursive = true;
    };
    ".claude/hooks" = {
      source = ./.claude/hooks;
      recursive = true;
    };
    ".claude/skills/empirical-prompt-tuning" = {
      source = "${pkgs.fetchFromGitHub {
        owner = "mizchi";
        repo = "skills";
        rev = "2036fb480a8b442c7b6298595b38c9a7a25b97af";
        sha256 = "0bryjacahbzcsgsdpx6mfnl997k3q88dwkxrl77nyv9gcf6sx17k";
      }}/empirical-prompt-tuning";
      recursive = true;
    };
    ".claude/skills/eli5" = {
      source = "${pkgs.fetchFromGitHub {
        owner = "anthropics";
        repo = "claude-plugins-community";
        rev = "f4c9452f5ca091f1be7064d9faab1b001ea21645";
        sha256 = "01bskp4cs849iam6a5qim7fjrjyqxxfkcbyv0w03myzlj6gwiaw8";
      }}/eli5/skills/eli5";
      recursive = true;
    };
    # grill-me is only a user-invocable trigger whose SKILL.md says "Call the
    # Skill tool with grilling" — the actual behavior lives in grilling, so the
    # two must be installed together.
    ".claude/skills/grill-me" = {
      source = "${mattpocockSkills}/skills/productivity/grill-me";
      recursive = true;
    };
    ".claude/skills/grilling" = {
      source = "${mattpocockSkills}/skills/productivity/grilling";
      recursive = true;
    };
  };

  # Home Manager can also manage your environment variables through
  # 'home.sessionVariables'. These will be explicitly sourced when using a
  # shell provided by Home Manager. If you don't want to manage your shell
  # through Home Manager then you have to manually source 'hm-session-vars.sh'
  # located at either
  #
  #  ~/.nix-profile/etc/profile.d/hm-session-vars.sh
  #
  # or
  #
  #  ~/.local/state/nix/profiles/profile/etc/profile.d/hm-session-vars.sh
  #
  # or
  #
  #  /etc/profiles/per-user/snrsw/etc/profile.d/hm-session-vars.sh
  #

  # Claude Code's interactive setting toggles (e.g. `/effort`) persist to
  # ~/.claude/settings.json. A home.file symlink points into the read-only Nix
  # store, so those writes fail. Install a writable COPY instead: `/effort` and
  # friends stick within a session, and every `home-manager switch` re-applies
  # the declared defaults (effortLevel, plugins, hooks, statusLine, ...).
  home.activation.claudeSettingsWritable = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    $DRY_RUN_CMD mkdir -p "$HOME/.claude"
    $DRY_RUN_CMD rm -f "$HOME/.claude/settings.json"
    $DRY_RUN_CMD cp ${./.claude/settings.json} "$HOME/.claude/settings.json"
    $DRY_RUN_CMD chmod u+w "$HOME/.claude/settings.json"
  '';

  # Codex, like Claude Code, writes to its own config: /model, trust prompts and
  # hook approvals all land in ~/.codex. So neither file can be a store symlink.
  # config.toml is merged, because most of it is Codex's own state; hooks.json is
  # replaced, because it holds nothing but hooks. Codex asks for a changed hook
  # to be trusted again before it runs it.
  home.activation.codexConfigWritable = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    $DRY_RUN_CMD mkdir -p "$HOME/.codex"
    $DRY_RUN_CMD ${
      pkgs.python3.withPackages (ps: [ ps.tomlkit ])
    }/bin/python3 ${./.codex/merge_config.py} \
      ${./.codex/config.toml} "$HOME/.codex/config.toml" --untrust "$HOME"
    $DRY_RUN_CMD rm -f "$HOME/.codex/hooks.json"
    $DRY_RUN_CMD cp ${./.codex/hooks.json} "$HOME/.codex/hooks.json"
    $DRY_RUN_CMD chmod u+w "$HOME/.codex/hooks.json"
  '';

  home.activation.installClaudeCodeSetupPlugin = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    _cacheDir="$HOME/.claude/plugins/cache/claude-plugins-official/claude-code-setup/1.0.0"
    _pluginsFile="$HOME/.claude/plugins/installed_plugins.json"
    _pluginKey="claude-code-setup@claude-plugins-official"

    if [ ! -d "$_cacheDir" ]; then
      $DRY_RUN_CMD mkdir -p "$_cacheDir"
      $DRY_RUN_CMD cp -r "${claudePluginsOfficial}/plugins/claude-code-setup/." "$_cacheDir/"
      $DRY_RUN_CMD chmod -R u+w "$_cacheDir"
    fi

    if [ -z "$DRY_RUN_CMD" ] && [ -f "$_pluginsFile" ]; then
      if ! ${pkgs.jq}/bin/jq -e --arg k "$_pluginKey" '.plugins[$k]' "$_pluginsFile" > /dev/null 2>&1; then
        ${pkgs.jq}/bin/jq \
          --arg k "$_pluginKey" \
          --arg p "$_cacheDir" \
          '.plugins[$k] = [{"scope":"user","installPath":$p,"version":"1.0.0","installedAt":"2026-01-01T00:00:00.000Z","lastUpdated":"2026-01-01T00:00:00.000Z","gitCommitSha":"205b6e0b30366a969412d9aab7b99bea99d58db1"}]' \
          "$_pluginsFile" > "$_pluginsFile.tmp" && mv "$_pluginsFile.tmp" "$_pluginsFile"
      fi
    fi
  '';

  programs.git = {
    enable = true;
    settings = {
      init.defaultBranch = "main";
      pull.rebase = true;
      push.autoSetupRemote = true;
    };
  };

  programs.gh = {
    enable = true;
    settings = {
      git_protocol = "ssh";
      editor = "vim";
    };
  };

  programs.delta = {
    enable = true;
    enableGitIntegration = true;
    options = {
      navigate = true;
      line-numbers = true;
      side-by-side = true;
    };
  };

  # The package differs per platform (cask on darwin, nixGL-wrapped nixpkgs
  # build on linux); only the settings are shared.
  programs.ghostty = {
    enable = true;
    enableFishIntegration = true;
    settings = {
      font-family = "UDEV Gothic 35NFLG";
      font-size = 12;
      theme = "Github Light Default";
      background-opacity = 0.9;
      link-url = true;
      keybind = "global:cmd+backquote=toggle_quick_terminal";
    };
  };

  programs.vscode = {
    enable = true;
    profiles.default = {
      extensions = with pkgs.vscode-extensions; [
            github.github-vscode-theme
            pkief.material-icon-theme
            ms-vscode-remote.remote-containers
            ms-azuretools.vscode-containers
          ] ++ pkgs.vscode-utils.extensionsFromVscodeMarketplace [
            {
              name = "python";
              publisher = "ms-python";
              version = "2026.4.0";
              sha256 = "0aib3xpg28kr7gw3y0731dzd3a0mz9gn2c9r2070kkg57jywnqa3";
            }
            {
              name = "moonlight";
              publisher = "atomiks";
              version = "0.11.1";
              sha256 = "0klbgjwx9hvjlri604j6i9scj005wbw31h7dxw5zzrnnlcxx2wb1";
            }
            {
              name = "nix";
              publisher = "bbenoist";
              version = "1.0.1";
              sha256 = "0zd0n9f5z1f0ckzfjr38xw2zzmcxg1gjrava7yahg5cvdcw6l35b";
            }
          ];
      userSettings = {
        # Theme
        "workbench.colorTheme" = "GitHub Light";
        "workbench.iconTheme" = "material-icon-theme";

        # Editor
        "files.autoSave" = "afterDelay";
        "editor.formatOnSave" = true;
        "files.trimTrailingWhitespace" = true;
        "files.insertFinalNewline" = true;
        "files.trimFinalNewlines" = true;

        # GitHub Copilot
        "github.copilot.enable" = {
          "*" = true;
          "plaintext" = false;
          "markdown" = true;
          "scminput" = false;
        };
        "github.copilot.nextEditSuggestions.enabled" = true;

        # Claude
        "claudeCode.preferredLocation" = "sidebar";

        # Terminal (Nix fish). The per-OS profile keys and the absolute fish
        # path live in darwin.nix / linux.nix.
        "terminal.integrated.fontFamily" = "JetBrainsMono Nerd Font";
        "terminal.integrated.fontSize" = 14;
      };
    };
  };

  programs.fish = {
    enable = true;
    functions = {
      proj = {
        description = "Navigate to project roots within ghq-managed repositories";
        body = ''
          set -l selected (ghq list --full-path | roots | fzf --height 40% --reverse)
          if test -n "$selected"
              cd -- "$selected"
              commandline -f repaint
          end
        '';
      };
      repos = {
        description = "Navigate to a ghq-managed repository";
        body = ''
          set -l selected (ghq list --full-path | fzf --height 40% --reverse)
          if test -n "$selected"
              cd -- "$selected"
              commandline -f repaint
          end
        '';
      };
      workspace = {
        description = "Open a ghq-managed repository in the current VSCode window";
        body = ''
          set -l selected (ghq list --full-path | fzf --height 40% --reverse)
          if test -n "$selected"
              cd -- "$selected"
              code --add .
              commandline -f repaint
          end
        '';
      };
      worktrees = {
        description = "Switch to a git worktree";
        body = ''
          set -l selected (git wt | tail -n +2 | fzf --height 40% --reverse | awk '{print $(NF-1)}')
          if test -n "$selected"
              git wt "$selected"
              commandline -f repaint
          end
        '';
      };
    };
    shellAbbrs = {
      cat = "bat";
      ls = "eza --icons --git";
      la = "eza -T -L 1 -a -l --icons";
      lt = "eza -T -L 3 -a --icons";
      lta = "eza -T -L 3 -a -l --icons";
      getrepo = "ghq get";
      gcps = ''gcloud config set project $(gcloud projects list --format="value(projectId)" | fzf) && echo -e "\nYour current config is:\n" && gcloud config list'';
      awsps = ''export AWS_PROFILE=$(aws configure list-profiles | fzf) && echo -e "\nSelected AWS Profile: $AWS_PROFILE"'';
      k8sctx = ''kubectl config use-context $(kubectl config get-contexts -o name | fzf) && echo -e "\nCurrent context:" && kubectl config current-context'';
      # beep is platform-specific — see darwin.nix / linux.nix.
    };

    interactiveShellInit = ''
      # Nix PATH
      fish_add_path /nix/var/nix/profiles/default/bin
      fish_add_path ~/.nix-profile/bin

      # oh-my-posh
      oh-my-posh init fish --config 'bubblesextra' | source

      # gcloud
      if test -f ~/.nix-profile/share/google-cloud-sdk/path.fish.inc
        source ~/.nix-profile/share/google-cloud-sdk/path.fish.inc
      end

      # aws cli completion
      if type -q aws_completer
        complete -c aws -f -a '(begin; set -lx COMP_SHELL fish; set -lx COMP_LINE (commandline); aws_completer | sed \'s/ $//\'; end)'
      end

      # aws profile completion for --profile flag
      complete -c aws -l profile -f -a '(aws configure list-profiles 2>/dev/null)'

      # kubectl context completion
      if type -q kubectl
        complete -c kubectl -l context -f -a '(kubectl config get-contexts -o name 2>/dev/null)'
        complete -c kubectl -n "config use-context" -f -a '(kubectl config get-contexts -o name 2>/dev/null)'
      end

      # git wt
      git wt --init fish | source
    '';

    loginShellInit = ''
      # gh cli - gh-triage extension
      if not gh extension list | grep -q "k1LoW/gh-triage"
        gh extension install k1LoW/gh-triage
      end
    '';
  };

  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
  };

  # comma (`, <tool>`) backed by the prebuilt nix-index database, so missing
  # tools can be run without installing them globally.
  programs.nix-index.enable = true;
  programs.nix-index-database.comma.enable = true;

  programs.yazi = {
    enable = true;
    enableFishIntegration = true;
    shellWrapperName = "y";
    settings = {
      mgr = {
        ratio = [1 2 4];
        show_hidden = true;
      };
      opener = {
        edit = [{ run = ''hx "$@"''; block = true; }];
      };
    };
  };

  programs.helix = {
    enable = true;
    settings = {
      theme = "github_light_transparent";
      editor = {
        file-picker.hidden = false;
        # clipboard-provider is platform-specific — see darwin.nix / linux.nix.
        line-number = "relative";
        cursorline = true;
        color-modes = true;
        auto-save = true;
        rulers = [80 120];
        indent-guides.render = true;
        lsp = {
          display-inlay-hints = true;
          display-messages = true;
        };
        soft-wrap.enable = true;
      };
    };
    themes = {
      github_light_transparent = {
        inherits = "github_light";
        "ui.background" = {};
      };
    };
    extraPackages = with pkgs; [
      # Python
      python3Packages.python-lsp-server
      ruff
      # Go
      gopls
      delve
      # Rust
      rust-analyzer
      # TypeScript
      typescript-language-server
      typescript
      # YAML
      yaml-language-server
    ];
    languages = {
      language-server = {
        pylsp.config.plugins = {
          ruff = {
            enabled = true;
            formatEnabled = true;
          };
        };
      };
      language = [
        {
          name = "python";
          language-servers = [ "pylsp" ];
          auto-format = true;
        }
        {
          name = "go";
          language-servers = [ "gopls" ];
          auto-format = true;
        }
        {
          name = "rust";
          language-servers = [ "rust-analyzer" ];
          auto-format = true;
        }
        {
          name = "typescript";
          language-servers = [ "typescript-language-server" ];
          auto-format = true;
        }
        {
          name = "tsx";
          language-servers = [ "typescript-language-server" ];
          auto-format = true;
        }
        {
          name = "yaml";
          language-servers = [ "yaml-language-server" ];
          auto-format = true;
        }
      ];
    };
  };

  xdg = {
    enable = true;
    dataFile."gh-triage/default.yml".source = ./gh-triage/default.yml;
  };

  # Let Home Manager install and manage itself.
  programs.home-manager.enable = true;
}

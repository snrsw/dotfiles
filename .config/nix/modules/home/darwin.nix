{ pkgs, username, ... }:

# macOS-only half of the home configuration. Everything platform-neutral lives
# in home.nix; linux.nix is this file's counterpart.

{
  # Daily pull + switch that catches up after the Mac was off.
  imports = [ ./auto-switch.nix ];

  home.homeDirectory = "/Users/${username}";

  home.packages = [
    # orbstack bundles kubectl, so no separate kubectl entry is needed here.
    pkgs.orbstack
    # Claude Desktop app only (no bin/claude wrapper to avoid conflict with claude-code CLI)
    (pkgs.brewCasks.claude.overrideAttrs (old: {
      installPhase = ''
        mkdir -p "$out/Applications/Claude.app"
        cp -R . "$out/Applications/Claude.app"
      '';
    }))
    # The bundle ships as Aibo.app; the cask renames it on install, which
    # brew-nix does not do.
    (pkgs.brewCasks.claude-duet.overrideAttrs (old: {
      installPhase = ''
        mkdir -p "$out/Applications/Claude Duet.app"
        cp -R . "$out/Applications/Claude Duet.app"
      '';
    }))
    pkgs.brewCasks.codex-app
    pkgs.brewCasks.cotypist
    # Rex.app plus the `rex` CLI; see the rex-app overlay in flake.nix.
    pkgs.rex-app
    # Clipboard manager; see the paco-app overlay in flake.nix.
    pkgs.paco-app
  ];

  # Nix pins Rex's version, and the app lives in the read-only store, so
  # Sparkle could only nag about updates it can't install. Bump via flake.nix.
  targets.darwin.defaults."com.superlogical.rex".SUEnableAutomaticChecks = false;

  # Same for Claude Duet, which also installs updates by default. Bump with
  # `nix flake update brew-api`.
  targets.darwin.defaults."com.anthropic.aibo.macOS" = {
    SUEnableAutomaticChecks = false;
    SUAutomaticallyUpdate = false;
  };

  # Same for Paco. Bump via flake.nix.
  targets.darwin.defaults."jp.kiok.paco" = {
    SUEnableAutomaticChecks = false;
    SUAutomaticallyUpdate = false;
  };

  # Rex config. init.lua keeps the hand-written bindings (./rex/init.lua) and
  # loads rex-annotate (annotate terminal output, hand the notes to an agent).
  # annotate.lua is pinned to a reviewed commit: Rex runs it with the user's
  # privileges, so re-read it before bumping `rev`.
  # ./rex/annotate-on-note.patch adds setup{ on_note = { [verdict] = fn } } so
  # a verdict can run an action instead of saving a note, and has annotate
  # mode pass the pane the text came from. Re-check it applies when bumping.
  xdg.configFile."rex/annotate.lua".source = "${
    pkgs.applyPatches {
      name = "rex-annotate-patched";
      src = pkgs.fetchFromGitHub {
        owner = "alecharmon";
        repo = "rex-annotate";
        rev = "cc81ffb849f883ec32f490f46ea546fb8891635c";
        hash = "sha256-15+opuhDA5PNm//kZ9NdNCqhQSr1YwkzwdA/RfLL7vo=";
      };
      patches = [ ./rex/annotate-on-note.patch ];
    }
  }/annotate.lua";
  # The "ask in a new pane" verdict: ask about the quote in a new session of
  # the pane's agent (any program), in a split beside it, with the pane's
  # recent output as context.
  xdg.configFile."rex/agent_ask.lua".source = ./rex/agent_ask.lua;
  # The Rex server's PATH is minimal on macOS; hand annotate the CLI directly.
  xdg.configFile."rex/init.lua".text = ''
    ${builtins.readFile ./rex/init.lua}
    local ask = require("agent_ask")
    local annotate = require("annotate")
    local verdicts = {}
    for _, v in ipairs(annotate.defaults.verdicts) do verdicts[#verdicts + 1] = v end
    verdicts[#verdicts + 1] = ask.label
    annotate.setup{
      rex = "${pkgs.rex-app}/bin/rex",
      verdicts = verdicts,
      on_note = { [ask.label] = ask.open },
    }
  '';

  # nixpkgs has no darwin ghostty build; take the cask.
  programs.ghostty.package = pkgs.brewCasks.ghostty;

  # pbcopy/pbpaste.
  programs.helix.settings.editor.clipboard-provider = "pasteboard";

  programs.vscode.profiles.default.userSettings = {
    "terminal.integrated.defaultProfile.osx" = "fish";
    "terminal.integrated.profiles.osx" = {
      "fish" = {
        "path" = "/Users/${username}/.nix-profile/bin/fish";
      };
    };
  };

  programs.fish.shellAbbrs.beep = "afplay /System/Library/Sounds/Glass.aiff";
}

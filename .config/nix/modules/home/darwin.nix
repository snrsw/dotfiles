{ pkgs, username, ... }:

# macOS-only half of the home configuration. Everything platform-neutral lives
# in home.nix; linux.nix is this file's counterpart.

{
  home.homeDirectory = "/Users/${username}";

  home.packages = [
    pkgs.raycast
    # orbstack bundles kubectl, so no separate kubectl entry is needed here.
    pkgs.orbstack
    # Claude Desktop app only (no bin/claude wrapper to avoid conflict with claude-code CLI)
    (pkgs.brewCasks.claude.overrideAttrs (old: {
      installPhase = ''
        mkdir -p "$out/Applications/Claude.app"
        cp -R . "$out/Applications/Claude.app"
      '';
    }))
    pkgs.brewCasks.codex-app
    pkgs.brewCasks.cotypist
    # Rex.app plus the `rex` CLI; see the rex-app overlay in flake.nix.
    pkgs.rex-app
  ];

  # Nix pins Rex's version, and the app lives in the read-only store, so
  # Sparkle could only nag about updates it can't install. Bump via flake.nix.
  targets.darwin.defaults."com.superlogical.rex".SUEnableAutomaticChecks = false;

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
  # The fork verdict: ask about the quote in a fork of the pane's Claude
  # session, in a split beside it. Relies on the rex-session-map.sh
  # SessionStart hook to know the pane's session ID.
  xdg.configFile."rex/claude_fork.lua".source = ./rex/claude_fork.lua;
  # The Rex server's PATH is minimal on macOS; hand annotate the CLI directly.
  xdg.configFile."rex/init.lua".text = ''
    ${builtins.readFile ./rex/init.lua}
    local fork = require("claude_fork")
    local annotate = require("annotate")
    local verdicts = {}
    for _, v in ipairs(annotate.defaults.verdicts) do verdicts[#verdicts + 1] = v end
    verdicts[#verdicts + 1] = fork.label
    annotate.setup{
      rex = "${pkgs.rex-app}/bin/rex",
      verdicts = verdicts,
      on_note = { [fork.label] = fork.open },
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

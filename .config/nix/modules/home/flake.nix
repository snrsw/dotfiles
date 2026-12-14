{
  description = "Home Manager configuration";

  inputs = {
    # Specify the source of Home Manager and Nixpkgs.
    nixpkgs.url = "github:nixos/nixpkgs/nixos-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # brew-api carries the Homebrew cask data; track it directly so
    # `nix flake update brew-api` keeps casks (e.g. cotypist) current.
    brew-api = {
      url = "github:BatteredBunny/brew-api";
      flake = false;
    };
    brew-nix = {
      url = "github:BatteredBunny/brew-nix";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.brew-api.follows = "brew-api";
    };
    # prv ("Pull-Request like View" CLI) and agnt (TUI for local Claude Code /
    # Codex sessions) publish every release tag to FlakeHub. `*` resolves to
    # the highest published version, so `nix flake update` moves both to their
    # newest release. Neither follows our nixpkgs: each keeps its own pin, which
    # keeps prv's node_modules FOD hash valid.
    prv.url = "https://flakehub.com/f/snrsw/prv/*";
    agnt.url = "https://flakehub.com/f/snrsw/agnt/*";
    llm-agents.url = "github:numtide/llm-agents.nix";
    nix-claude-code.url = "github:ryoppippi/nix-claude-code";
    nix-index-database.url = "github:nix-community/nix-index-database";
    nix-index-database.inputs.nixpkgs.follows = "nixpkgs";
    # nixGL: wraps GUI apps so they find the host's OpenGL driver. Needed only
    # on a non-NixOS distro, where the driver lives outside the Nix store.
    nixgl = {
      url = "github:nix-community/nixGL";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs =
    {
      nixpkgs,
      home-manager,
      brew-nix,
      prv,
      agnt,
      llm-agents,
      nix-claude-code,
      nix-index-database,
      nixgl,
      ...
    }:
    let
      lib = nixpkgs.lib;
      username = builtins.getEnv "USER";

      systems = [
        "aarch64-darwin"
        "x86_64-linux"
      ];
      isDarwin = system: lib.hasSuffix "darwin" system;

      # Tools with no nixpkgs package, installed from an upstream release
      # archive. Asset naming is not uniform — `mo` ships .zip on darwin but
      # .tar.gz on linux — so record the exact asset name and unpacked hash
      # per system rather than deriving either.
      moAsset = {
        aarch64-darwin = {
          name = "mo_v0.20.1_darwin_arm64.zip";
          hash = "sha256-MUUOR2sHdNUJXpHHeyQYFyRWX1Fm6DbQybJeh8CQHZc=";
        };
        x86_64-linux = {
          name = "mo_v0.20.1_linux_amd64.tar.gz";
          hash = "sha256-RQ2ZZcN0MARlrdxKswfIDNaXoDbR7QNpHrCJ5xh25Ew=";
        };
      };
      newrelicAsset = {
        aarch64-darwin = {
          name = "newrelic-cli_0.111.7_Darwin_arm64.tar.gz";
          hash = "sha256-qb09bIWrYX1bTTzLJ+vVDYGvyeI8z4vULzPSKgYfdOI=";
        };
        x86_64-linux = {
          name = "newrelic-cli_0.111.7_Linux_x86_64.tar.gz";
          hash = "sha256-9gxpOrDqCqrCrOnIzPN5csfJLAD5bKYHh3Iv2KRl4wY=";
        };
      };

      overlaysFor =
        system:
        [
          nix-claude-code.overlays.default
        ]
        # brew-nix exposes Homebrew casks, which exist only on darwin.
        ++ lib.optionals (isDarwin system) [ brew-nix.overlays.default ]
        ++ [
          (final: prev: {
            # llm-agents.nix dropped its blueprint-based `overlays` output;
            # expose its packages under `pkgs.llm-agents.<name>` ourselves to
            # keep home.nix's `llm-agents.codex` ref working.
            llm-agents = llm-agents.packages.${final.stdenv.hostPlatform.system} or { };

            prv = prv.packages.${final.stdenv.hostPlatform.system}.default;
            # agnt skips its PTY tests in the Nix build sandbox, but its skip
            # list misses these two, which drive a real shell too and fail on
            # linux (the darwin sandbox is off). Drop once agnt skips them.
            agnt = agnt.packages.${final.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
              checkFlags = (old.checkFlags or [ ]) ++ [
                "--skip=ui::tests::a_shell_that_has_not_drawn_yet_says_it_is_starting"
                "--skip=ui::tests::the_text_area_holds_the_shell_and_what_it_printed"
              ];
            });

            direnv = prev.direnv.overrideAttrs (_: { doCheck = false; });

            mo = final.stdenv.mkDerivation rec {
              pname = "mo";
              version = "0.20.1";

              src = final.fetchzip {
                url = "https://github.com/k1LoW/mo/releases/download/v${version}/${moAsset.${final.stdenv.hostPlatform.system}.name}";
                hash = moAsset.${final.stdenv.hostPlatform.system}.hash;
                stripRoot = false;
              };

              installPhase = ''
                install -Dm755 mo $out/bin/mo
              '';
            };

            newrelic-cli = final.stdenv.mkDerivation rec {
              pname = "newrelic-cli";
              version = "0.111.7";

              src = final.fetchzip {
                url = "https://github.com/newrelic/newrelic-cli/releases/download/v${version}/${newrelicAsset.${final.stdenv.hostPlatform.system}.name}";
                hash = newrelicAsset.${final.stdenv.hostPlatform.system}.hash;
                stripRoot = false;
              };

              installPhase = ''
                install -Dm755 newrelic $out/bin/newrelic
              '';
            };

            git-wt = final.buildGoModule rec {
              pname = "git-wt";
              version = "0.25.0";

              src = final.fetchFromGitHub {
                owner = "k1LoW";
                repo = "git-wt";
                rev = "v${version}";
                hash = "sha256-QdyONDVokpOaH5dI5v1rmaymCgIiWZ16h26FAIsAHPc=";
              };

              vendorHash = "sha256-O4vqouNxvA3GvrnpRO6GXDD8ysPfFCaaSJVFj2ufxwI=";
              subPackages = [ "." ];
              ldflags = [ "-s" "-w" ];
            };

            roots = final.buildGoModule rec {
              pname = "roots";
              version = "0.4.1";

              src = final.fetchFromGitHub {
                owner = "k1LoW";
                repo = "roots";
                rev = "v${version}";
                hash = "sha256-ACMRfWY/lhc3C/KVhuUyS1rgkSHGWPxZrmYt+pXupJI=";
              };

              vendorHash = "sha256-uxcT5VzlTCxxnx09p13mot0wVbbas/otoHdg7QSDt4E=";
              subPackages = [ "." ];
              ldflags = [ "-s" "-w" ];
            };
          })
        ]
        # VS Code 1.129 moved the bundled ripgrep (`@vscode/ripgrep-universal`,
        # introduced in 1.122) into `node_modules.asar.unpacked` on darwin, but
        # nixpkgs' generic.nix still chmods it under plain `node_modules`, so the
        # darwin build fails with:
        #   chmod: cannot access '.../@vscode/ripgrep-universal/bin/darwin-arm64/rg'
        # Point the chmod at the real path. The path is inside the macOS .app
        # bundle, so this override is darwin-only — linux ships plain vscode.
        # Drop it once nixpkgs chmods the darwin ripgrep under
        # node_modules.asar.unpacked.
        ++ lib.optionals (isDarwin system) [
          (final: prev: {
            # Rex (Superlogical's terminal multiplexer) has no Homebrew cask and
            # no nixpkgs package. Its Sparkle appcast publishes versioned DMGs,
            # so pin one of those rather than the moving `latest.dmg`. To bump:
            # take the newest <enclosure url> from
            # https://blob.superlogical.com/public/rex-app/preview-arm64/appcast.xml
            # and `nix store prefetch-file` it. The bundle carries the server
            # and the `rex` CLI (Helpers/Rex Server.rex); expose the CLI on PATH
            # so it works outside Rex terminals too.
            rex-app = final.stdenvNoCC.mkDerivation rec {
              pname = "rex-app";
              version = "1.0.1-2304";

              src = final.fetchurl {
                url = "https://blob.superlogical.com/public/rex-app/preview-arm64/Rex-${version}.dmg";
                hash = "sha256-2QbzdM45Lb2jCqrtD0g8zb1jHBNq3imL1PhdVqOjEnA=";
              };

              nativeBuildInputs = [ final._7zz ];
              # -snl keeps the bundle's symlinks (Sparkle.framework) as links,
              # or the code signature no longer verifies.
              unpackPhase = ''
                7zz x -snl "$src" -o"$TMPDIR/dmg" > /dev/null
              '';
              dontFixup = true;

              installPhase = ''
                app=$(find "$TMPDIR/dmg" -maxdepth 2 -name Rex.app -type d | head -1)
                mkdir -p "$out/Applications" "$out/bin"
                cp -R "$app" "$out/Applications/Rex.app"
                ln -s "$out/Applications/Rex.app/Contents/Helpers/Rex Server.rex/Contents/MacOS/rex" "$out/bin/rex"
              '';

              meta.platforms = [ "aarch64-darwin" ];
            };

            # Paco (clipboard manager) has no Homebrew cask or nixpkgs package
            # either; pinned the same way as Rex. To bump: take the newest
            # <enclosure url> from https://paco-assets.kiok.jp/appcast.xml
            # (version is <shortVersionString>-<sparkle:version>).
            paco-app = final.stdenvNoCC.mkDerivation rec {
              pname = "paco-app";
              version = "1.0.1-11";

              src = final.fetchurl {
                url = "https://paco-assets.kiok.jp/releases/Paco-${version}.dmg";
                hash = "sha256-ZZ1+m+ppMnkaYjvgUsJ6rQWwDF/SSAdhnXH90APSfY4=";
              };

              nativeBuildInputs = [ final._7zz ];
              # -snl: see rex-app.
              unpackPhase = ''
                7zz x -snl "$src" -o"$TMPDIR/dmg" > /dev/null
              '';
              dontFixup = true;

              installPhase = ''
                mkdir -p "$out/Applications"
                cp -R "$TMPDIR/dmg/Paco.app" "$out/Applications/Paco.app"
              '';

              meta.platforms = [ "aarch64-darwin" ];
            };

            vscode =prev.vscode.overrideAttrs (_: {
              postPatch = ''
                chmod +x "Contents/Resources/app/node_modules.asar.unpacked/@vscode/ripgrep-universal/bin/darwin-arm64/rg"
              '';
            });
          })
        ];

      pkgsFor =
        system:
        import nixpkgs {
          inherit system;
          overlays = overlaysFor system;
          config.allowUnfree = true;
        };

      mkHome =
        system:
        home-manager.lib.homeManagerConfiguration {
          pkgs = pkgsFor system;
          modules = [
            ./home.nix
            (if isDarwin system then ./darwin.nix else ./linux.nix)
            nix-index-database.homeModules.default
          ];
          extraSpecialArgs = {
            inherit username nixgl;
          };
        };
    in
    {
      homeConfigurations =
        # Explicit per-system targets, so either platform's config can be
        # evaluated (or built, given a builder) from the other machine.
        lib.listToAttrs (
          map (system: {
            name = "${username}@${system}";
            value = mkHome system;
          }) systems
        )
        // {
          # Bare `$USER` follows the machine you are on, keeping one switch
          # command for both platforms. The flake already reads $USER, so
          # evaluation is impure either way.
          ${username} = mkHome builtins.currentSystem;
        };

      formatter = lib.genAttrs systems (system: (pkgsFor system).nixfmt-rfc-style);
    };
}

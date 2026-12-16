{ config, pkgs, username, ... }:

# Daily `git pull` + `home-manager switch`, so the flake.lock that
# update-flake-lock.yml merges each morning reaches this Mac without a manual
# switch.
#
# launchd's StartCalendarInterval catches up a run missed during sleep, but
# not one missed while the Mac was powered off. So the agent wakes at every
# login and on the hour, and the script decides: it switches only if no run
# has succeeded since the latest TARGET_HOUR:00. A missed day therefore runs
# at the next boot (login) or wake, and a failed run retries the next hour.
#
# Log:   ~/Library/Logs/home-manager-auto-switch.log
# Force: rm ~/.local/state/home-manager-auto-switch/last-success
# Stop:  launchctl bootout gui/$(id -u)/org.nix-community.home.home-manager-auto-switch

let
  repoDir = "${config.home.homeDirectory}/src/github.com/snrsw/dotfiles";
  flakeDir = "${repoDir}/.config/nix/modules/home";
  stateDir = "${config.xdg.stateHome}/home-manager-auto-switch";

  autoSwitch = pkgs.writeShellApplication {
    name = "home-manager-auto-switch";
    # GNU date, the same on both platforms.
    runtimeInputs = [ pkgs.coreutils pkgs.git ];
    text = ''
      TARGET_HOUR=9
      stamp="${stateDir}/last-success"
      mkdir -p "${stateDir}"

      # Latest TARGET_HOUR:00 at or before now.
      now=$(date +%s)
      due=$(date -d "today $TARGET_HOUR:00" +%s)
      if [ "$now" -lt "$due" ]; then
        due=$(date -d "yesterday $TARGET_HOUR:00" +%s)
      fi
      last=$(cat "$stamp" 2>/dev/null || echo 0)
      if [ "$last" -ge "$due" ]; then
        exit 0
      fi

      notify() {
        /usr/bin/osascript -e "display notification \"$1\" with title \"home-manager auto-switch\"" || true
      }

      echo "=== $(date -Is) auto-switch start"

      # launchd's PATH is minimal; home-manager shells out to nix.
      export PATH="/nix/var/nix/profiles/default/bin:${config.home.profileDirectory}/bin:$PATH"
      # flake.nix reads $USER (evaluation is --impure).
      export USER="${username}"

      # A local edit or a diverged branch blocks the pull; switch what is
      # checked out anyway, as a manual switch would.
      if ! git -C "${repoDir}" pull --ff-only; then
        echo "warning: git pull failed; switching the current checkout"
        notify "git pull failed; switched the current checkout"
      fi

      if home-manager switch --flake "${flakeDir}#${username}" --impure -b backup; then
        echo "$now" > "$stamp"
        echo "=== $(date -Is) auto-switch done"
      else
        echo "=== $(date -Is) auto-switch FAILED; retrying next hour"
        notify "switch failed; see ~/Library/Logs/home-manager-auto-switch.log"
        exit 1
      fi
    '';
  };
in
{
  home.packages = [ autoSwitch ];

  launchd.agents.home-manager-auto-switch = {
    enable = true;
    config = {
      ProgramArguments = [ "${autoSwitch}/bin/home-manager-auto-switch" ];
      # Login covers power-on; the hourly tick covers wake and retries.
      RunAtLoad = true;
      StartCalendarInterval = [ { Minute = 0; } ];
      ProcessType = "Background";
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/home-manager-auto-switch.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/home-manager-auto-switch.log";
    };
  };
}

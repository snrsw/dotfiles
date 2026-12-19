{ config, lib, pkgs, username, ... }:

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
# Updating ~/Applications/Home Manager Apps needs macOS's App Management
# permission, which a background job can't prompt for. launchd therefore runs
# a tiny launcher copied to a stable path, which spawns the script below; TCC
# attributes the job to the launcher, so granting it once is enough:
#   System Settings > Privacy & Security > App Management > + >
#   ~/.local/libexec/home-manager-auto-switch-launcher
# (Cmd-Shift-. shows hidden folders.) The launcher is recopied only when its
# bytes change, e.g. on a compiler bump; re-grant then. A denied run sends a
# notification saying so.
#
# Log:   ~/Library/Logs/home-manager-auto-switch.log
# Force: rm ~/.local/state/home-manager-auto-switch/last-success
# Stop:  launchctl bootout gui/$(id -u)/org.nix-community.home.home-manager-auto-switch

let
  repoDir = "${config.home.homeDirectory}/src/github.com/snrsw/dotfiles";
  flakeDir = "${repoDir}/.config/nix/modules/home";
  stateDir = "${config.xdg.stateHome}/home-manager-auto-switch";
  launcherPath = "${config.home.homeDirectory}/.local/libexec/home-manager-auto-switch-launcher";

  # Spawns (not execs) the script so this binary stays the responsible
  # process TCC checks. The script is reached through the profile, so the
  # launcher's bytes, and with them the grant, survive script changes.
  launcher = pkgs.runCommandCC "home-manager-auto-switch-launcher" { } ''
    mkdir -p $out/bin
    cat > launcher.c <<'EOF'
    #include <errno.h>
    #include <spawn.h>
    #include <stdio.h>
    #include <string.h>
    #include <sys/wait.h>
    extern char **environ;
    int main(void) {
      char *script = "${config.home.profileDirectory}/bin/home-manager-auto-switch";
      char *argv[] = { script, NULL };
      pid_t pid;
      int err = posix_spawn(&pid, script, NULL, NULL, argv, environ);
      if (err) {
        fprintf(stderr, "launcher: %s: %s\n", script, strerror(err));
        return 127;
      }
      int status;
      while (waitpid(pid, &status, 0) < 0)
        if (errno != EINTR) return 1;
      return WIFEXITED(status) ? WEXITSTATUS(status) : 128 + WTERMSIG(status);
    }
    EOF
    $CC -O2 -o $out/bin/home-manager-auto-switch-launcher launcher.c
  '';

  autoSwitch = pkgs.writeShellApplication {
    name = "home-manager-auto-switch";
    # GNU date, the same on both platforms.
    runtimeInputs = [ pkgs.coreutils pkgs.git pkgs.gnugrep ];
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

      out="${stateDir}/last-run.log"
      if home-manager switch --flake "${flakeDir}#${username}" --impure -b backup 2>&1 | tee "$out"; then
        echo "$now" > "$stamp"
        echo "=== $(date -Is) auto-switch done"
      else
        echo "=== $(date -Is) auto-switch FAILED; retrying next hour"
        if grep -q "permission denied when trying to update apps" "$out"; then
          notify "App Management denied; grant ~/.local/libexec/home-manager-auto-switch-launcher"
        else
          notify "switch failed; see ~/Library/Logs/home-manager-auto-switch.log"
        fi
        exit 1
      fi
    '';
  };
in
{
  home.packages = [ autoSwitch ];

  # A real copy, not a store symlink: TCC keys the grant on this path and
  # the binary's code hash, so copy only when the bytes change.
  home.activation.installAutoSwitchLauncher = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    src=${launcher}/bin/home-manager-auto-switch-launcher
    if ! cmp -s "$src" "${launcherPath}"; then
      run mkdir -p "$(dirname "${launcherPath}")"
      run install -m 755 "$src" "${launcherPath}"
    fi
  '';

  launchd.agents.home-manager-auto-switch = {
    enable = true;
    config = {
      ProgramArguments = [ launcherPath ];
      # Login covers power-on; the hourly tick covers wake and retries.
      RunAtLoad = true;
      StartCalendarInterval = [ { Minute = 0; } ];
      ProcessType = "Background";
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/home-manager-auto-switch.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/home-manager-auto-switch.log";
    };
  };
}

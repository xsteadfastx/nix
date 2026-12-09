# xsteadfastx.org is built from its own flake (the GitHub mirror of the blog)
# and published here, but deliberately NOT as a flake input of this repo: an
# input would mean a nixos-rebuild on abed for every blog post, and the Matrix
# bot that will publish later only ever commits. So this host polls the repo,
# builds, and moves the `blog` profile.
#
# The profile is the pointer, not a symlink of our own: it is atomic, keeps
# generations (`--rollback`, `--list-generations`) and is a GC root, so the
# path Caddy serves can never be collected underneath it.
{ pkgs, ... }:
let
  state = "/var/lib/xsteadfastx.org";
  profile = "/nix/var/nix/profiles/blog";
  # The git+ prefix is not cosmetic: without it nix treats an https URL as a
  # tarball and fails with "Unrecognized archive format".
  #
  # GitHub, not git.xsfx.dev: Forgejo runs on this very host, so a colmena apply
  # restarts it — and the unit, started by that same activation, pulled straight
  # into a 502. The mirror is pushed to alongside the primary remote.
  repo = "git+https://github.com/xsteadfastx/blog.git";
in
{
  systemd.tmpfiles.rules = [ "d ${state} 0755 root root - -" ];

  systemd.services.xsteadfastx-org = {
    description = "Build and publish xsteadfastx.org from git";
    wants = [ "network-online.target" ];
    after = [ "network-online.target" ];
    path = [
      pkgs.nix
      pkgs.git
      pkgs.coreutils
    ];
    serviceConfig = {
      Type = "oneshot";
      # Building and moving the profile both write the store; doing it as root
      # avoids a trusted-user for exactly one job.
      User = "root";
      TimeoutStartSec = "30min";
    };
    script = ''
      set -eu
      state=${state}
      profile=${profile}

      rev=$(git ls-remote ${builtins.replaceStrings [ "git+" ] [ "" ] repo} refs/heads/main | cut -f1)
      [ -n "$rev" ] || { echo "ls-remote returned nothing"; exit 1; }

      # Nothing to do when this rev is already live — and the second test
      # matters: without it a commit that does not build would be rebuilt on
      # every tick, pinning a CPU core at 100% for as long as it stays broken.
      [ "$rev" = "$(cat $state/rev 2>/dev/null || echo none)" ] && exit 0
      [ "$rev" = "$(cat $state/broken 2>/dev/null || echo none)" ] && exit 0

      if ! out=$(nix build --no-link --print-out-paths "${repo}?rev=$rev" | head -1); then
        echo "$rev" > $state/broken
        exit 1
      fi

      nix-env -p "$profile" --set "$out"

      # The flake's own smoke check ran during nix build; this one looks at the
      # tree Caddy actually reads. No HTTP probe yet: until DNS points here
      # Caddy has no certificate for the name, so an https check against
      # localhost would fail for the wrong reason.
      if ! grep -q 'id=logo' "$profile/index.html" || ! test -s "$profile/fonts/SpaceMono-Regular.woff2"; then
        echo "published tree looks wrong, rolling back"
        nix-env -p "$profile" --rollback
        echo "$rev" > $state/broken
        exit 1
      fi

      echo "$rev" > $state/rev
      rm -f $state/broken

      # Every generation is a full 349 MB output path. auto-optimise-store
      # hardlinks identical files, so an old generation only costs what
      # actually changed — but the count still needs a lid.
      nix-env -p "$profile" --delete-generations +5
    '';
  };

  systemd.timers.xsteadfastx-org = {
    description = "Poll the blog repo for new commits";
    wantedBy = [ "timers.target" ];
    timerConfig = {
      OnBootSec = "2min";
      # Relative to the last run rather than a fixed wall-clock minute, so it
      # does not line up with every other timer on the box.
      OnUnitActiveSec = "5min";
      AccuracySec = "30s";
      RandomizedDelaySec = "30s";
    };
  };
}

# modules/restic-verified.sh the way modules/darwin/restic-s3.nix runs it on
# nix-darwin: `run` only, no systemd, no inputs, the paths as arguments
# instead of --files-from, the config from modules/darwin/restic-s3-config.nix.
# Against a local repository:
#  - a good run is verified (metrics: failed 0, a timestamp, the snapshot),
#  - a required path that is missing fails the run with reason `source`,
#    and the metrics say so,
#  - the next good run clears it again,
#  - an unreachable repository fails the run at the backup,
#  - <prefix>backup_last_run_duration_seconds holds the phases each of these
#    runs reached (backup, verify, forget) and no others,
#  - `stop` (the NixOS unit's ExecStopPost) counts a phase it interrupted,
#    never below 0, and drops the durations of a run that never started.
# Runs on both systems: `nix build .#checks.<system>.restic-verified-darwin`.
{ pkgs }:
let
  policy = import ../modules/restic-policy.nix;
  verified = pkgs.writeShellApplication {
    name = "restic-verified";
    runtimeInputs = [
      pkgs.restic
      pkgs.coreutils
      pkgs.findutils
      pkgs.jq
    ];
    text = import ../modules/restic-verified-script.nix { inherit (policy) metricPrefix; };
  };
  config =
    root:
    pkgs.writeText "restic-verified-t.json" (
      builtins.toJSON (
        import ../modules/darwin/restic-s3-config.nix {
          name = "t";
          stateDir = "${root}/state";
          textfileDir = "${root}/textfile";
          job = policy // {
            paths = [
              "${root}/src/dir"
              "${root}/src/file"
            ];
          };
        }
      )
    );
in
pkgs.runCommand "restic-verified-darwin"
  {
    nativeBuildInputs = [
      pkgs.restic
      pkgs.gnugrep
    ];
  }
  ''
    set -euo pipefail
    # The build directory differs from the paths baked into the config, so
    # work under a fixed root.
    root=/tmp/rvd
    # Also when an assertion fails: on a Mac the directory stays behind owned
    # by that build's user, and the next build then cannot write to it.
    trap 'rm -rf "$root"' EXIT
    export HOME=$TMPDIR
    mkdir -p $root/src/dir $root/state $root/textfile
    echo a > $root/src/dir/a
    echo b > $root/src/file
    export RESTIC_REPOSITORY=$root/repo RESTIC_PASSWORD=test RESTIC_CACHE_DIR=$TMPDIR/cache
    restic init -q
    cfg=${config "/tmp/rvd"}
    m=$root/textfile/restic-verified-t.prom

    # The phases in the duration metric, sorted, comma-separated.
    phases() {
      { grep -E '^nixlab_backup_last_run_duration_seconds\{backup="t",phase="[a-z]+"\} [0-9]+\.[0-9]{6}$' $m || true; } |
        sed -E 's/.*phase="([a-z]+)".*/\1/' | sort | paste -sd,
    }
    expect_phases() {
      if [ "$(phases)" != "$1" ]; then
        echo "duration phases: got '$(phases)', want '$1'" >&2
        exit 1
      fi
    }

    ${pkgs.lib.getExe verified} run "$cfg"
    grep -qx 'nixlab_backup_last_run_failed{backup="t",reason=""} 0' $m
    ! grep -q 'nixlab_backup_verified_timestamp_seconds{backup="t"} 0$' $m
    grep -q 'nixlab_backup_verified_snapshot_info{backup="t",snapshot=' $m
    expect_phases backup,forget,verify

    rm $root/src/file
    if ${pkgs.lib.getExe verified} run "$cfg"; then
      echo "a run without a required path was verified" >&2
      exit 1
    fi
    # restic 0.20 also exits 3 for the missing file, which adds backup-partial
    # to the reasons (0.18 exited 0): `source` is in the list either way.
    grep -q 'nixlab_backup_last_run_failed{backup="t",reason="\([^",]*,\)*source\(,[^",]*\)*"} 1' $m
    # Stored and checked anyway, but no forget.
    expect_phases backup,verify

    echo b > $root/src/file
    ${pkgs.lib.getExe verified} run "$cfg"
    grep -qx 'nixlab_backup_last_run_failed{backup="t",reason=""} 0' $m
    expect_phases backup,forget,verify

    mv $root/repo $root/repo.away
    if ${pkgs.lib.getExe verified} run "$cfg"; then
      echo "a run without its repository was verified" >&2
      exit 1
    fi
    grep -q 'nixlab_backup_last_run_failed{backup="t",reason="backup-exit-[0-9]*"} 1' $m
    expect_phases backup
    mv $root/repo.away $root/repo

    # The stop step as systemd runs it (ExecStopPost; nix-darwin has none).
    # Stopped during a phase, with the clock stepped back since it began: the
    # phase counts, at 0 rather than a negative value, and only once.
    echo inv > $root/state/t.run
    echo "backup $(($(date +%s) + 3600))000000" > $root/state/t.phase
    INVOCATION_ID=inv SERVICE_RESULT=signal ${pkgs.lib.getExe verified} stop "$cfg"
    grep -qx 'nixlab_backup_last_run_duration_seconds{backup="t",phase="backup"} 0.000000' $m
    expect_phases backup
    test ! -e $root/state/t.phase
    # Failed before the script ran (prepare step): no durations at all.
    INVOCATION_ID=next SERVICE_RESULT=exit-code ${pkgs.lib.getExe verified} stop "$cfg"
    expect_phases ""

    touch $out
  ''

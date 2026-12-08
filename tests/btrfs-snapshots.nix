# The scripts of modules/restic-btrfs-snapshots.nix. `to` is deleted before
# every snapshot, so the test checks that no entry can delete a live source:
# evaluation rejects a `to` that is, or lies above, the `from` of ANY entry
# (not only its own) or two entries share a `to`, and the scripts themselves
# refuse, with nothing
# deleted, when a symlink in the path of `to` leads to a source. btrfs is a
# stub that logs its arguments; the rest is the real script run by bash.
# `nix build .#checks.x86_64-linux.btrfs-snapshots`.
{ pkgs }:
let
  inherit (pkgs) lib;
  stub = pkgs.writeShellScriptBin "btrfs" ''
    echo "$*" >> "$BTRFS_LOG"
  '';
  snap = import ../modules/restic-btrfs-snapshots.nix {
    pkgs = pkgs // {
      btrfs-progs = stub;
    };
  };
  evaluates = entries: (builtins.tryEval (builtins.deepSeq (snap entries) true)).success;

  # Evaluation.
  accepted = {
    "one entry" = [
      {
        from = "/srv/a";
        to = "/snapshots/a";
      }
    ];
    "independent entries" = [
      {
        from = "/srv/a";
        to = "/snapshots/a";
      }
      {
        from = "/srv/b";
        to = "/snapshots/b";
      }
    ];
    "root as the source" = [
      {
        from = "/";
        to = "/snapshots/root";
      }
    ];
    "inside its own source" = [
      {
        from = "/srv/a";
        to = "/srv/a/.restic";
      }
    ];
    "a sibling that only shares the name's start" = [
      {
        from = "/srv/b";
        to = "/srv/b-old";
      }
    ];
    "destinations that only share a name's start" = [
      {
        from = "/srv/a";
        to = "/snapshots/x";
      }
      {
        from = "/srv/b";
        to = "/snapshots/x-old";
      }
    ];
  };
  rejected = {
    "to is from" = [
      {
        from = "/srv/a";
        to = "/srv/a";
      }
    ];
    "to above from" = [
      {
        from = "/srv/a/b";
        to = "/srv/a";
      }
    ];
    "to is /" = [
      {
        from = "/srv/a";
        to = "/";
      }
    ];
    "to is the source of the next entry" = [
      {
        from = "/srv/a";
        to = "/srv/b";
      }
      {
        from = "/srv/b";
        to = "/snapshots/b";
      }
    ];
    "to is the source of the previous entry" = [
      {
        from = "/srv/b";
        to = "/snapshots/b";
      }
      {
        from = "/srv/a";
        to = "/srv/b";
      }
    ];
    "to lies above the source of another entry" = [
      {
        from = "/srv/b/c";
        to = "/snapshots/c";
      }
      {
        from = "/srv/a";
        to = "/srv/b";
      }
    ];
    "two entries share a to" = [
      {
        from = "/srv/a";
        to = "/snapshots/x";
      }
      {
        from = "/srv/b";
        to = "/snapshots/x";
      }
    ];
    "one to lies above the other" = [
      {
        from = "/srv/a";
        to = "/snapshots";
      }
      {
        from = "/srv/b";
        to = "/snapshots/b";
      }
    ];
    "a path with a doubled slash" = [
      {
        from = "/srv/a";
        to = "//snapshots/a";
      }
    ];
  };
  evalChecks =
    lib.mapAttrsToList (
      name: entries:
      if evaluates entries then true else throw "restic-btrfs-snapshots: wrongly rejected: ${name}"
    ) accepted
    ++ lib.mapAttrsToList (
      name: entries:
      if evaluates entries then throw "restic-btrfs-snapshots: wrongly accepted: ${name}" else true
    ) rejected
    ++ [
      (
        (snap [ ]).prepare == "" && (snap [ ]).cleanup == ""
        || throw "restic-btrfs-snapshots: no entries must give empty scripts"
      )
    ];

  # The scripts run against a real directory tree with symlinks.
  t = "/tmp/btrfs-snapshots-test";
  cases = [
    {
      name = "an ordinary snapshot";
      entries = [
        {
          from = "${t}/srv/a";
          to = "${t}/snap/a";
        }
      ];
      part = "prepare";
      log = [
        "subvolume delete ${t}/snap/a"
        "subvolume snapshot -r ${t}/srv/a ${t}/snap/a"
      ];
    }
    {
      name = "its cleanup";
      entries = [
        {
          from = "${t}/srv/a";
          to = "${t}/snap/a";
        }
      ];
      part = "cleanup";
      log = [ "subvolume delete ${t}/snap/a" ];
    }
    {
      name = "inside its own source";
      entries = [
        {
          from = "${t}/srv/a";
          to = "${t}/srv/a/restic";
        }
      ];
      part = "prepare";
      log = [
        "subvolume delete ${t}/srv/a/restic"
        "subvolume snapshot -r ${t}/srv/a ${t}/srv/a/restic"
      ];
    }
    {
      name = "a sibling that only shares the name's start";
      entries = [
        {
          from = "${t}/srv/a";
          to = "${t}/srv/a-old";
        }
      ];
      part = "cleanup";
      log = [ "subvolume delete ${t}/srv/a-old" ];
    }
    {
      name = "a symlinked parent leads to the source (prepare)";
      entries = [
        {
          from = "${t}/srv/a";
          to = "${t}/alias/a";
        }
      ];
      part = "prepare";
      refused = true;
    }
    {
      name = "a symlinked parent leads to the source (cleanup)";
      entries = [
        {
          from = "${t}/srv/a";
          to = "${t}/alias/a";
        }
      ];
      part = "cleanup";
      refused = true;
    }
    {
      name = "to is a symlink to the source";
      entries = [
        {
          from = "${t}/srv/a";
          to = "${t}/link";
        }
      ];
      part = "prepare";
      refused = true;
    }
    {
      name = "to is a symlink to a directory above the source";
      entries = [
        {
          from = "${t}/srv/a";
          to = "${t}/up";
        }
      ];
      part = "prepare";
      refused = true;
    }
    {
      name = "a symlink leads to the source of another entry";
      entries = [
        {
          from = "${t}/srv/a";
          to = "${t}/snap/a";
        }
        {
          from = "${t}/srv/b";
          to = "${t}/alias/a";
        }
      ];
      part = "prepare";
      refused = true;
    }
  ];

  caseScript =
    c:
    let
      script = pkgs.writeText "script" (snap c.entries).${c.part};
      wanted = lib.concatMapStringsSep "\n" (l: "echo ${lib.escapeShellArg l}") (c.log or [ ]);
    in
    ''
      echo "--- ${c.name}"
      rm -rf ${t}
      mkdir -p ${t}/srv/a ${t}/srv/b ${t}/snap/a ${t}/srv/a/restic ${t}/srv/a-old
      ln -s ${t}/srv ${t}/alias
      ln -s ${t}/srv/a ${t}/link
      ln -s ${t}/srv ${t}/up
      : > "$BTRFS_LOG"
      rc=0
      bash ${script} 2> err || rc=$?
      ${
        if c.refused or false then
          ''
            [ "$rc" = 1 ] || { echo "exit $rc, expected 1"; cat err; exit 1; }
            [ ! -s "$BTRFS_LOG" ] || { echo "btrfs ran:"; cat "$BTRFS_LOG"; exit 1; }
            grep -q 'deleting nothing' err || { echo "no message:"; cat err; exit 1; }
          ''
        else
          ''
            [ "$rc" = 0 ] || { echo "exit $rc, expected 0"; cat err; exit 1; }
            { ${if wanted == "" then ":" else wanted}; } > want
            diff want "$BTRFS_LOG" || exit 1
          ''
      }
    '';
in
assert builtins.all (x: x) evalChecks;
pkgs.runCommand "btrfs-snapshots"
  {
    nativeBuildInputs = [
      pkgs.bash
      pkgs.coreutils
      pkgs.diffutils
      pkgs.gnugrep
    ];
  }
  ''
    export BTRFS_LOG=$PWD/btrfs.log
    ${lib.concatMapStrings caseScript cases}
    rm -rf ${t}
    touch $out
  ''

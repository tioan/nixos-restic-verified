# Changelog

## v0.2.1 – 2026-12-09

Test only.

- Test fix: a missing path may add `backup-partial` to the failure reasons (restic 0.20 exits 3 where 0.18 exited 0).
- Test fix: the nix-darwin script test removes its fixed work directory also when an assertion fails.

## v0.2.0 – 2026-11-30

- New metric `<prefix>backup_last_run_duration_seconds{backup,phase}` with the phases `backup`, `verify` and `forget`, failed runs included. A phase the run did not reach is left out, not written as 0.

## v0.1.1 – 2026-11-21

- nix-darwin: prune grouped by host, as on NixOS. Before, a changed path list left the old group's snapshots in place for good. Both systems now share their forget arguments, pinned by `checks.<system>.prune-args`.

## v0.1.0 – 2026-11-21

First release.

- `nixosModules.restic-verified`: verification around `services.restic.backups`. Required paths and declared inputs are checked before the backup, and the snapshot is read back and checked afterwards. A failed check tags the snapshot `unverified`, and the verified timestamp and forget/prune move only after a verified run.
- Metrics for node_exporter's textfile collector, written atomically; a failure stays reported until a verified run clears it.
- `restic-s3` and `restic-s3-sops`: S3 jobs, one bucket per job, with optional read-only btrfs snapshots and credentials as files or from sops-nix.
- `darwinModules.restic-s3` and `restic-s3-sops`: the same verification from launchd on nix-darwin.
- `lib.btrfsSnapshots` and NixOS VM tests plus a nix-darwin script test.

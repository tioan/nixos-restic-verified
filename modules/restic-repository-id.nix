# The spelling of a restic `repository` that two jobs can be compared by.
# restic opens `/repo`, `local:/repo`, `/repo/` and `//repo/./` as the same
# directory; evaluation sees four different strings. An absolute local path
# is returned as `local:/<path>` with doubled and trailing slashes and `.`
# segments removed. Everything else (s3:, rest:, sftp:, rclone:, a relative
# path) is returned as written, and `..` is not resolved: evaluation cannot
# see symlinks or mounts, so two names of one directory can still differ.
{ lib }:
repository:
let
  path = lib.removePrefix "local:" repository;
in
if lib.hasPrefix "/" path then
  "local:/"
  + lib.concatStringsSep "/" (lib.filter (s: s != "" && s != ".") (lib.splitString "/" path))
else
  repository

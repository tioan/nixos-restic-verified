# modules/restic-repository-id.nix: the spellings restic opens as one local
# repository compare equal, other repositories do not. Evaluation only.
# `nix build .#checks.<system>.repository-id`.
{ pkgs }:
let
  inherit (pkgs) lib;
  id = import ../modules/restic-repository-id.nix { inherit lib; };
  same = [
    [
      "/repo"
      "local:/repo"
    ]
    [
      "/repo"
      "/repo/"
    ]
    [
      "/repo"
      "//repo"
    ]
    [
      "/repo/sub"
      "local:/repo//sub/./"
    ]
    [
      "local:/repo"
      "local:/repo/"
    ]
    [
      "/"
      "local:/"
    ]
  ];
  different = [
    [
      "/repo"
      "/repo-old"
    ]
    [
      "/repo"
      "/repo/sub"
    ]
    [
      "/a/b"
      "/a/../b"
    ]
    [
      "s3:https://s3.example.org/bucket"
      "s3:https://s3.example.org/other"
    ]
    [
      "sftp:backup@host:/repo"
      "/repo"
    ]
    [
      "repo"
      "local:repo"
    ]
  ];
  checks =
    map (
      p:
      let
        a = builtins.elemAt p 0;
        b = builtins.elemAt p 1;
      in
      if id a == id b then true else throw "${a} and ${b} must be one repository, got ${id a} and ${id b}"
    ) same
    ++ map (
      p:
      let
        a = builtins.elemAt p 0;
        b = builtins.elemAt p 1;
      in
      if id a != id b then true else throw "${a} and ${b} must stay two repositories, both gave ${id a}"
    ) different
    ++ [
      (
        id "s3:https://s3.example.org/bucket" == "s3:https://s3.example.org/bucket"
        || throw "a remote repository is returned as written"
      )
    ];

  # The assertion of the module, with two pruned jobs.
  sharing =
    repos:
    let
      cfg =
        (import (pkgs.path + "/nixos/lib/eval-config.nix") {
          inherit (pkgs.stdenv.hostPlatform) system;
          modules = [
            ../modules/restic-verified.nix
            {
              services.restic.backups = lib.mapAttrs (_: repository: {
                inherit repository;
                paths = [ "/data" ];
                initialize = false;
                passwordFile = "/password";
                pruneOpts = [ "--keep-last 1" ];
              }) repos;
              services.resticVerified.jobs = lib.mapAttrs (_: _: { }) repos;
            }
          ];
        }).config;
    in
    lib.filter (
      m: lib.hasPrefix "services.resticVerified.jobs." m && lib.hasInfix "shares its repository" m
    ) (map (a: a.message) (lib.filter (a: !a.assertion) cfg.assertions));
  assertionChecks = [
    (
      sharing {
        a = "/repo";
        b = "local:/repo";
      } != [ ]
      || throw "/repo and local:/repo must be rejected as one repository"
    )
    (
      sharing {
        a = "/repo";
        b = "/repo/";
      } != [ ]
      || throw "/repo and /repo/ must be rejected as one repository"
    )
    (
      sharing {
        a = "/repo";
        b = "/other";
      } == [ ]
      || throw "/repo and /other are two repositories"
    )
  ];
in
assert builtins.all (x: x) (checks ++ assertionChecks);
pkgs.runCommand "repository-id" { } "touch $out"

{
  config,
  lib,
  pkgs,
  ...
}:
let
  secretsFile = ../../secrets/backup.json;
  backupEnabled = builtins.pathExists secretsFile;
  stagingDir = "/var/backups/homelab-state";
  servicePath = lib.makeBinPath [
    pkgs.coreutils
    config.systemd.package
  ];

  snapshotScript = pkgs.writeScriptBin "homelab-backup-snapshot" ''
    #!${pkgs.python3}/bin/python3
    import os
    import shutil
    import sqlite3
    import subprocess
    from pathlib import Path

    STAGING = Path("${stagingDir}")
    RSYNC = "${pkgs.rsync}/bin/rsync"
    SQLITE_MAGIC = b"SQLite format 3\x00"
    SIDECARS = ("-wal", "-shm", "-journal")
    SOURCES = [
        (Path("/var/lib/homelab-media"), ["logs", "log"]),
        (Path("/var/lib/recyclarr"), ["logs", "log", "resources"]),
    ]

    def is_sqlite(path):
        try:
            with path.open("rb") as handle:
                return handle.read(16) == SQLITE_MAGIC
        except OSError:
            return False

    def backup_sqlite(source, destination):
        destination.parent.mkdir(parents=True, exist_ok=True)
        stat = source.stat()
        if destination.exists():
            destination.unlink()
        destination.touch()
        os.chown(destination, stat.st_uid, stat.st_gid)
        os.chmod(destination, stat.st_mode & 0o7777)
        source_conn = sqlite3.connect(str(source), timeout=30)
        try:
            dest_conn = sqlite3.connect(str(destination))
            try:
                source_conn.backup(dest_conn)
                result = dest_conn.execute("PRAGMA quick_check").fetchone()
                if not result or result[0] != "ok":
                    raise RuntimeError("quick_check failed for " + str(destination))
            finally:
                dest_conn.close()
        finally:
            source_conn.close()

    def main():
        if STAGING.exists():
            shutil.rmtree(STAGING)
        (STAGING / "var/lib").mkdir(parents=True, mode=0o700)
        for source, excluded in SOURCES:
            destination = STAGING / str(source).lstrip("/")
            command = [RSYNC, "-aHAX"]
            for name in excluded:
                command.append("--exclude=" + name + "/")
            for suffix in SIDECARS:
                command.append("--exclude=*" + suffix)
            command += [str(source) + "/", str(destination) + "/"]
            subprocess.run(command, check=True)
            databases = 0
            for root, dirs, files in os.walk(source):
                dirs[:] = [directory for directory in dirs if directory not in excluded]
                for filename in files:
                    if filename.endswith(SIDECARS):
                        continue
                    path = Path(root) / filename
                    if not is_sqlite(path):
                        continue
                    relative = path.relative_to(source)
                    backup_sqlite(path, destination / relative)
                    databases += 1
            print("snapshot " + str(source) + ": " + str(databases) + " sqlite databases")

    if __name__ == "__main__":
        main()
  '';

  markBackupSuccess = pkgs.writeShellScript "mark-homelab-backup-success" ''
    set -eu
    export PATH=${servicePath}
    install -d -m 0700 /var/lib/homelab-backup
    date +%s > /var/lib/homelab-backup/last-success.tmp
    chmod 0600 /var/lib/homelab-backup/last-success.tmp
    mv /var/lib/homelab-backup/last-success.tmp /var/lib/homelab-backup/last-success
  '';
in
{
  config = lib.mkIf backupEnabled {
    sops.secrets = {
      homelab-backup-restic-password = {
        sopsFile = secretsFile;
        key = "restic-password";
      };
      homelab-backup-r2-access-key-id = {
        sopsFile = secretsFile;
        key = "r2-access-key-id";
      };
      homelab-backup-r2-secret-access-key = {
        sopsFile = secretsFile;
        key = "r2-secret-access-key";
      };
      homelab-backup-r2-account-id = {
        sopsFile = secretsFile;
        key = "r2-account-id";
      };
      homelab-backup-r2-bucket = {
        sopsFile = secretsFile;
        key = "r2-bucket";
      };
    };

    sops.templates = {
      "homelab-backup-repository" = {
        content = ''
          s3:https://${config.sops.placeholder.homelab-backup-r2-account-id}.r2.cloudflarestorage.com/${config.sops.placeholder.homelab-backup-r2-bucket}
        '';
        mode = "0400";
      };
      "homelab-backup-r2.env" = {
        content = ''
          AWS_ACCESS_KEY_ID=${config.sops.placeholder.homelab-backup-r2-access-key-id}
          AWS_SECRET_ACCESS_KEY=${config.sops.placeholder.homelab-backup-r2-secret-access-key}
          AWS_DEFAULT_REGION=auto
        '';
        mode = "0400";
      };
    };

    services.restic.backups.homelab-state = {
      repositoryFile = config.sops.templates."homelab-backup-repository".path;
      passwordFile = config.sops.secrets.homelab-backup-restic-password.path;
      environmentFile = config.sops.templates."homelab-backup-r2.env".path;
      paths = [ stagingDir ];
      initialize = true;
      pruneOpts = [
        "--keep-daily 7"
        "--keep-weekly 4"
        "--keep-monthly 6"
      ];
      runCheck = true;
      checkOpts = [ "--read-data-subset=10%" ];
      timerConfig = {
        OnCalendar = "04:00";
        RandomizedDelaySec = "15m";
        Persistent = true;
      };

      # Take a consistent local snapshot without stopping the media stack:
      # SQLite databases are copied with the online backup API while other
      # files are copied with rsync. Restic then uploads the staged copy.
      backupPrepareCommand = "${snapshotScript}/bin/homelab-backup-snapshot";
      backupCleanupCommand = ''
        set -eu
        export PATH=${servicePath}
        rm -rf ${stagingDir}
      '';
    };

    # Only mark a successful snapshot after the backup, retention prune and
    # integrity check all exit successfully.
    systemd.services."restic-backups-homelab-state".serviceConfig.ExecStartPost = "${
      markBackupSuccess
    }";

    systemd.tmpfiles.settings."20-homelab-backup" = {
      "/var/lib/homelab-backup" = {
        d = {
          mode = "0700";
          user = "root";
          group = "root";
        };
      };
    };
  };
}

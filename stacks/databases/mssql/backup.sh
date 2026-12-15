#!/usr/bin/env bash
#
# SQL Server backups, run on the host against the running `mssql` container.
#
#   backup.sh full   whole database          (e.g. weekly)
#   backup.sh diff   changes since last full (e.g. daily)   <- incremental
#   backup.sh log    transaction log          (e.g. every 15 min)
#
# Restore chain: last full -> latest diff -> every log backup after it.
#
# Every user database is switched to the FULL recovery model (required for log
# backups). A diff or log backup for a database that has no full backup yet is
# replaced by a full one, so a new database is covered on the first run.
# Files land in the `mssql-backup` volume (/var/opt/mssql/backup) and are pruned
# after RETENTION_DAYS. Copy that volume off the host as part of your normal sync.
#
# Example cron:
#   0 1 * * 0     /path/backup.sh full
#   0 1 * * 1-6   /path/backup.sh diff
#   */15 * * * *  /path/backup.sh log

set -Eeuo pipefail

type="${1:-}"
container="${MSSQL_CONTAINER:-mssql}"
retention_days="${RETENTION_DAYS:-14}"

case "$type" in
  full | diff | log) ;;
  *) echo "usage: $0 full|diff|log" >&2; exit 2 ;;
esac

# The SA password is read inside the container, so it never appears on the host
# command line.
docker exec -i -e BACKUP_TYPE="$type" -e RETENTION_DAYS="$retention_days" "$container" bash -s <<'INNER'
set -Eeuo pipefail
SQLCMD=/opt/mssql-tools18/bin/sqlcmd
DIR=/var/opt/mssql/backup
mkdir -p "$DIR"

"$SQLCMD" -S localhost -U sa -P "$MSSQL_SA_PASSWORD" -No -b -h -1 -W -Q "
SET NOCOUNT ON;
DECLARE @type varchar(4) = '$BACKUP_TYPE';
DECLARE @dir  nvarchar(260) = '$DIR';
DECLARE @stamp varchar(15) = FORMAT(SYSUTCDATETIME(), 'yyyyMMdd_HHmmss');
DECLARE @db sysname, @sql nvarchar(max), @kind varchar(4), @ext varchar(4);

DECLARE c CURSOR LOCAL FAST_FORWARD FOR
  SELECT name FROM sys.databases
  WHERE database_id > 4 AND state_desc = 'ONLINE' AND is_read_only = 0;
OPEN c; FETCH NEXT FROM c INTO @db;
WHILE @@FETCH_STATUS = 0
BEGIN
  SET @kind = @type;
  IF @kind <> 'full' AND NOT EXISTS (
      SELECT 1 FROM msdb.dbo.backupset
      WHERE database_name = @db AND type = 'D' AND is_copy_only = 0)
    SET @kind = 'full';

  SET @sql = N'ALTER DATABASE ' + QUOTENAME(@db) + N' SET RECOVERY FULL;';
  EXEC (@sql);

  SET @ext = CASE @kind WHEN 'log' THEN 'trn' ELSE 'bak' END;
  SET @sql = N'BACKUP ' + CASE @kind WHEN 'log' THEN N'LOG ' ELSE N'DATABASE ' END
           + QUOTENAME(@db) + N' TO DISK = N''' + @dir + N'/' + @db + N'_' + @kind
           + N'_' + @stamp + N'.' + @ext + N''' WITH COMPRESSION, CHECKSUM'
           + CASE @kind WHEN 'diff' THEN N', DIFFERENTIAL' ELSE N'' END + N';';
  EXEC (@sql);
  PRINT @kind + ' backup done: ' + @db;
  FETCH NEXT FROM c INTO @db;
END
CLOSE c; DEALLOCATE c;"

find "$DIR" -type f \( -name '*.bak' -o -name '*.trn' \) -mtime +"${RETENTION_DAYS:-14}" -delete
INNER

# Splunk Configuration Backup Script (`splunk_etc_backup.sh`)

A lightweight, fault-tolerant Bash script for backing up Splunk Enterprise or Universal Forwarder configurations (`/opt/splunk/etc`) and the `splunk` user's crontab on Linux hosts.

## What This Script Does

1. **Backs Up Splunk Crontab:** Copies `/var/spool/cron/splunk` (if present) into `/opt/splunk/etc/splunk.crontab.bck` so scheduled Splunk jobs are included in the configuration archive.
2. **Creates a Compressed Archive:** Packages `/opt/splunk/etc/` into `/tmp/<hostname>_YYYY-MM-DD.tar.gz`. Tolerates `tar` exit code `1` (files modified during read) while aborting and cleaning up on fatal errors (exit code `2`).
3. **Transfers & Verifies Storage:** Uses `rsync` to copy the archive to the target backup directory (`/SplunkBackup` by default) only after confirming the destination directory exists. If the backup mount is unavailable, the archive is safely retained in `/tmp`.
4. **Rotates Old Backups:** Deletes archives matching `<hostname>_*.tar.gz` older than the retention period (`DAYSTOKEEP=7` by default) and logs every removed file.
5. **Self-Backs Up the Script:** Automatically copies a newer version of `splunk_etc_backup.sh` into the backup directory whenever the script is updated.
6. **Centralized Logging:** Redirects all `stdout` and `stderr` with timestamps to `/opt/splunk/var/log/backup.log` and ensures `splunk:splunk` ownership.

## Configuration Variables

Edit the top section of `splunk_etc_backup.sh` to match your environment:

| Variable | Default | Description |
| :--- | :--- | :--- |
| `SPLUNK_HOME` | `/opt/splunk` | Base installation path of Splunk. |
| `BCKDIR` | `/SplunkBackup` | Destination directory (local path or NFS/SMB mount) for archives. |
| `DAYSTOKEEP` | `7` | Number of days to retain previous backup archives. |
| `LOGFILE` | `/opt/splunk/var/log/backup.log` | Path to the execution log file. |

## Prerequisites

* Linux host (RHEL, Rocky, AlmaLinux, Ubuntu, Debian, etc.)
* `tar`, `rsync`, and `realpath` (standard `coreutils`)
* `root` privileges (required to read `/var/spool/cron/splunk` and manage ownership)

## Installation & Setup

### 1. Place and Secure the Script
Store the script in `/usr/local/sbin/` and make it executable only by `root`:

```bash
sudo mv splunk_etc_backup.sh /usr/local/sbin/splunk_etc_backup.sh
sudo chown root:root /usr/local/sbin/splunk_etc_backup.sh
sudo chmod 750 /usr/local/sbin/splunk_etc_backup.sh
```

Ensure your target backup directory or mount point exists:

```bash
sudo mkdir -p /SplunkBackup
```

### 2. Test the Script Manually
Run the script once manually and check the log output and backup destination to verify permissions and paths before scheduling:

```bash
sudo /usr/local/sbin/splunk_etc_backup.sh
cat /opt/splunk/var/log/backup.log
ls -lh /SplunkBackup/
```

### 3. Add the Cron Job
Open `root`'s crontab editor:

```bash
sudo crontab -e
```

Add the following line to run the backup **daily at 2:00 AM**:

```cron
# Daily Splunk /etc configuration backup at 2:00 AM
0 2 * * * /usr/local/sbin/splunk_etc_backup.sh
```

### 4. Verify the Cron Entry
Confirm the schedule is saved and active:

```bash
sudo crontab -l
```

### 5. Configure Log Rotation (Optional)
Create `/etc/logrotate.d/splunk-backup` to prevent `backup.log` from growing indefinitely:

```text
/opt/splunk/var/log/backup.log {
    monthly
    create 0664 splunk splunk
    minsize 1M
    rotate 1
}
```

## Restoring from a Backup

To restore configurations from an archive:

1. Stop Splunk:
   ```bash
   sudo /opt/splunk/bin/splunk stop
   ```
2. Extract the archive back to `/opt/splunk`:
   ```bash
   sudo tar -xzf /SplunkBackup/<hostname>_YYYY-MM-DD.tar.gz -C /opt/splunk/
   ```
3. Ensure proper ownership and start Splunk:
   ```bash
   sudo chown -R splunk:splunk /opt/splunk/etc
   sudo /opt/splunk/bin/splunk start
   ```

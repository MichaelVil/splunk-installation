#!/usr/bin/env bash
#
# splunk_etc_backup.sh
#
# Description:
#   Archives the Splunk configuration directory (/opt/splunk/etc) and Splunk's
#   crontab into a compressed tarball, transfers it to a backup directory,
#   rotates old backups, and logs all activity.
#
# Usage:
#   ./splunk_etc_backup.sh
#
# Recommended Logrotate (/etc/logrotate.d/splunk-backup):
#   /opt/splunk/var/log/backup.log {
#       monthly
#       create 0664 splunk splunk
#       minsize 1M
#       rotate 1
#   }
# ------------------------------------------------------------------------------

set -o pipefail

# Ensure standard system paths are available when executed via cron
export PATH="/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"

### Adjustable Variables
SPLUNK_HOME="/opt/splunk"
BCKDIR="/SplunkBackup"
DAYSTOKEEP=7
LOGFILE="${SPLUNK_HOME}/var/log/backup.log"

### Runtime Variables
SCRIPT_PATH=$(realpath "$0")
SCRIPT_NAME=$(basename "$SCRIPT_PATH")
MYNAME=$(hostname -s)
BCKFILE="${MYNAME}_$(date +"%Y-%m-%d").tar.gz"
TMP_ARCHIVE="/tmp/${BCKFILE}"

### Output Redirection & Logging Setup
mkdir -p "$(dirname "$LOGFILE")"
exec 3>&1 4>&2
trap 'exec 2>&4 1>&3' 0 1 2 3
exec 1>>"$LOGFILE" 2>&1

log() {
  echo "$(date +"%Y-%m-%d %H:%M:%S") $1"
}

### 1. Archive File Creation
log "INFO - Starting Splunk configuration backup"

if [[ -f /var/spool/cron/splunk ]]; then
  cp -f /var/spool/cron/splunk "${SPLUNK_HOME}/etc/splunk.crontab.bck"
  chown splunk:splunk "${SPLUNK_HOME}/etc/splunk.crontab.bck" 2>/dev/null
fi

tar -zcf "$TMP_ARCHIVE" -C "$SPLUNK_HOME" etc/
RES=$?

if [[ $RES -eq 0 ]]; then
  log "INFO - Successfully created archive file ${BCKFILE}"
elif [[ $RES -eq 1 ]]; then
  log "WARN - Some files in ${BCKFILE} changed during archiving. Proceeding"
else
  log "ERROR - Failed to create ${BCKFILE} (exit code ${RES}). Aborting"
  rm -f "$TMP_ARCHIVE"
  exit 2
fi

### 2. Transfer Archive & Rotate Old Backups
if [[ -d "$BCKDIR" ]]; then
  if rsync --out-format='%t %o %f %C' "$TMP_ARCHIVE" "${BCKDIR}/"; then
    rm -f "$TMP_ARCHIVE"
    log "INFO - Transferred ${BCKFILE} to ${BCKDIR}"

    # Safely prune archives older than DAYSTOKEEP
    find "$BCKDIR" -maxdepth 1 -type f -name "${MYNAME}_*.tar.gz" -mtime +"$DAYSTOKEEP" -print -delete | \
      while read -r deleted_file; do
        log "INFO - Removed old archive: ${deleted_file}"
      done
  else
    log "ERROR - rsync to ${BCKDIR} failed. Retaining archive in /tmp"
  fi
else
  log "ERROR - Backup directory ${BCKDIR} does not exist or is unmounted. Retaining archive in /tmp"
  find /tmp -maxdepth 1 -type f -name "${MYNAME}_*.tar.gz" -mtime +"$DAYSTOKEEP" -delete
fi

### 3. Self-Backup of Script
if [[ -d "$BCKDIR" && "$SCRIPT_PATH" -nt "${BCKDIR}/${SCRIPT_NAME}" ]]; then
  if cp -f "$SCRIPT_PATH" "${BCKDIR}/${SCRIPT_NAME}"; then
    log "INFO - Successfully backed up ${SCRIPT_NAME} to ${BCKDIR}"
  else
    log "ERROR - Could not back up ${SCRIPT_NAME}"
  fi
fi

chown splunk:splunk "$LOGFILE" 2>/dev/null
exit 0

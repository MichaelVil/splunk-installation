# RHEL & RHEL-Derivative Splunk Removal Guide

Runbook for cleanly removing a standalone **Splunk Enterprise** (`/opt/splunk`) or **Splunk Universal Forwarder** (`/opt/splunkforwarder`) installation, its `systemd` units, and the OS tuning created by the preparation scripts on **Red Hat Enterprise Linux (RHEL)** and RHEL-compatible distributions (**Rocky Linux**, **AlmaLinux**, **Oracle Linux**, **CentOS**, and **Amazon Linux**).

## Prerequisites & Execution Order

Run all steps as `root`. Confirm whether you want to keep configuration/indexed data backups before running Step 4, because directory removal is irreversible.

| Order | Step | Required | Purpose |
| :--- | :--- | :--- | :--- |
| 1 | Back Up Config & KV Store | Optional | Archives `$SPLUNK_HOME/etc` and KV store data before removal |
| 2 | Stop & Disable `systemd` Boot-Start | Yes | Stops Splunk cleanly and removes the `Splunkd` / `SplunkForwarder` unit |
| 3 | Uninstall Package (`.rpm` or `.tgz`) | Yes | Removes the RPM database entry (if applicable) and `$SPLUNK_HOME` |
| 4 | Remove OS Tuning Artifacts | Optional | Cleans up THP service, `systemd` drop-in, PAM limits, and `sudoers` file |
| 5 | Remove `splunk` User & Group | Optional | Deletes the `splunk` account and group once no files remain |
| 6 | Close Firewall Ports & Verify | Optional | Reverts role-specific `firewalld` rules and checks for leftovers |

## Step 1: Back Up Configuration and KV Store *(Optional)*

```bash
SPLUNK_HOME="/opt/splunk"   # Use /opt/splunkforwarder for Universal Forwarder
BACKUP_DIR="/var/backups/splunk-removal-\$(date +%F-%H%M)"
mkdir -p "\$BACKUP_DIR"

# Trigger a KV store backup if removing Splunk Enterprise while it is still running
su - splunk -c "\${SPLUNK_HOME}/bin/splunk backup kvstore -archiveName pre_removal_kv" || true

tar -czf "\({BACKUP_DIR}/splunk-etc.tar.gz" -C "\)SPLUNK_HOME" etc
[ -d "\${SPLUNK_HOME}/var/lib/splunk/kvstorebackup" ] && \
  cp -a "\({SPLUNK_HOME}/var/lib/splunk/kvstorebackup" "\){BACKUP_DIR}/"
ls -lh "\$BACKUP_DIR"
```

- Skip this step on ephemeral hosts or lab rebuilds where data and local configs are discarded.
- Store `$BACKUP_DIR` outside `$SPLUNK_HOME` so Step 3 does not delete the archive.

## Step 2: Stop Splunk and Disable `systemd` Boot-Start

```bash
SPLUNK_HOME="/opt/splunk"
SERVICE_NAME="Splunkd"      # Use SplunkForwarder for Universal Forwarder

# Stop via systemd (or legacy init script on version 6 hosts)
systemctl stop "\(SERVICE_NAME" 2>/dev/null \vert{}\vert{} "\){SPLUNK_HOME}/bin/splunk" stop || true

# Remove Splunk-managed systemd unit / boot-start configuration
"\${SPLUNK_HOME}/bin/splunk" disable boot-start -systemd-managed 1 2>/dev/null || \
  "\${SPLUNK_HOME}/bin/splunk" disable boot-start 2>/dev/null || true

# Remove any leftover unit file and drop-in directory
rm -rf "/etc/systemd/system/\${SERVICE_NAME}.service" \
       "/etc/systemd/system/\${SERVICE_NAME}.service.d"
systemctl daemon-reload
systemctl reset-failed 2>/dev/null || true

# Confirm no splunkd or mongod processes remain
ps -ef | grep -E '[s]plunkd|[m]ongod' || true
```

- Running `disable boot-start` before deleting `$SPLUNK_HOME` removes Splunk's unit links cleanly.
- If a stray `splunkd` or `mongod` process remains after stopping, terminate it before deleting files on disk.

## Step 3: Remove the Splunk Package and Installation Directory

```bash
# Option A: Remove RPM package first if installed via .rpm (splunk or splunkforwarder)
if rpm -q splunk >/dev/null 2>&1; then
  dnf remove -y splunk
elif rpm -q splunkforwarder >/dev/null 2>&1; then
  dnf remove -y splunkforwarder
fi

# Option B (and cleanup after Option A): Delete remaining files, local configs, and data
rm -rf /opt/splunk
# rm -rf /opt/splunkforwarder
```

- `dnf remove` (use `yum remove` on RHEL 7) uninstalls package-managed binaries while leaving modified configs, apps, and indexed data in `/opt/splunk`.
- `rm -rf /opt/splunk` finishes the cleanup for both `.rpm` and `.tgz` installations. If you placed cold/frozen buckets on separate mount points, remove those directories separately.

## Step 4: Revert OS Preparation Artifacts *(Optional)*

```bash
# 1. Remove the THP boot service created by disable_splunk_thp.sh (RHEL 7-10)
systemctl disable --now disable-thp.service 2>/dev/null || true
rm -f /etc/systemd/system/disable-thp.service
systemctl daemon-reload

# 2. Remove the sudoers drop-in created by configure_splunk_sudo.sh
rm -f /etc/sudoers.d/splunk

# 3. Inspect /etc/security/limits.conf (or /etc/security/limits.d/) and remove splunk entries
grep -n "splunk" /etc/security/limits.conf /etc/security/limits.d/* 2>/dev/null || true
```

- Leave `root` entries in `/etc/security/limits.conf` and leave SELinux mode unchanged if other applications on the host depend on them.
- On RHEL 6 hosts where `disable_splunk_thp.sh` edited `/etc/rc.d/rc.local`, remove the `transparent_hugepage` lines from `/etc/rc.d/rc.local` manually.

## Step 5: Delete the `splunk` User and Group *(Optional)*

```bash
id splunk >/dev/null 2>&1 && userdel -r splunk 2>/dev/null || userdel splunk 2>/dev/null || true
getent group splunk >/dev/null 2>&1 && groupdel splunk || true
```

- Skip this step if you plan to reinstall Splunk on the same host with the same UID/GID (especially on shared NFS storage).
- Because `create_splunk_user.sh` set `$SPLUNK_HOME` as the user's home directory, `userdel` succeeds cleanly once `/opt/splunk` has been removed in Step 3.

## Step 6: Close `firewalld` Ports and Verify Clean Removal *(Optional)*

```bash
# Close only ports that no other service on this host uses (keep 22/tcp open)
for port in 8000/tcp 8089/tcp 8088/tcp 9997/tcp 9887/tcp 8191/tcp 8181/tcp 8080/tcp; do
  firewall-cmd --permanent --remove-port="\$port" 2>/dev/null || true
done
firewall-cmd --reload

# Final verification
rpm -qa | grep -i splunk || echo "No Splunk RPMs installed"
systemctl list-unit-files | grep -iE 'splunk|disable-thp' || echo "No Splunk systemd units left"
ls -ld /opt/splunk /opt/splunkforwarder 2>/dev/null || echo "Install directories removed"
```

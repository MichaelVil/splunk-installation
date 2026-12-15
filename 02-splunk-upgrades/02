# Standalone Splunk 8.1.x to 9.4.x Upgrade Guide — RPM Only (RHEL & Derivatives)

Runbook for stepping an RPM-installed standalone Linux instance (`/opt/splunk`, user `splunk`, managed by `systemd`) from **8.1.x** to **9.4.x** using `dnf` without skipping required hops.

## Required Upgrade Sequence

Jumping straight from `8.1.x` to `9.4.x` is unsupported because `9.0` drops legacy `mmapv1` storage and `9.4` drops MongoDB `4.2`. Step sequentially:

1. **Pre-flight checks** — confirm `AVX` CPU flags, over `50%` free disk, RPM package name, and app readiness.
2. **Offline backups** — archive `etc` and capture a KV store dump.
3. **Hop 1 (`8.1.x` to `9.0.x`)** — upgrade via RPM and move the KV store engine to `wiredTiger` and MongoDB `4.2`.
4. **Hop 2 (`9.0.x` to `9.2.x`)** — upgrade via RPM to complete intermediate schema and app migrations.
5. **Hop 3 (`9.2.x` to `9.4.x`)** — upgrade via RPM to transition MongoDB from `4.2` to `7.0` and validate.

## Step 1: Check Prerequisites

```bash
rpm -q splunk
grep -m1 -o 'avx[^ ]*' /proc/cpuinfo
df -h /opt /opt/splunk/var/lib/splunk
su - splunk -c "/opt/splunk/bin/splunk version"
su - splunk -c "/opt/splunk/bin/splunk show kvstore-status"
```

- Confirm `rpm -q splunk` returns the installed `8.1.x` package so `dnf upgrade` updates it in place.
- MongoDB `7.0` in `9.4.x` requires CPU `AVX` support and over `50%` free space on the KV store filesystem.
- Check custom TLS certificates before reaching `9.4.x` so both `serverAuth` and `clientAuth` extended key usages are present.
- Review premium app compatibility in the [Splunk 9.4 upgrade docs](https://splunk.com) before starting. Note that Data Fabric Search is removed upon entering `9.0.x`.

## Step 2: Back Up Config and KV Store

```bash
SNAP_DIR="/var/backups/splunk-81-$(date +%F)"
mkdir -p "$SNAP_DIR"
su - splunk -c "/opt/splunk/bin/splunk backup kvstore -archiveName pre_81_kv"
tar -czf "$SNAP_DIR/etc.tar.gz" -C /opt/splunk etc
cp -a /opt/splunk/var/lib/splunk/kvstorebackup "$SNAP_DIR/"
```

- Take a hypervisor snapshot too because Splunk offers no in-place downgrade (including via `dnf downgrade`).

## Step 3: Hop 1 — Upgrade `8.1.x` to `9.0.x` (`wiredTiger` + `4.2`)

```bash
systemctl stop Splunkd
dnf upgrade -y ./splunk-9.0.x.x86_64.rpm
chown -R splunk:splunk /opt/splunk
su - splunk -c "/opt/splunk/bin/splunk start --accept-license --answer-yes"
su - splunk -c "/opt/splunk/bin/splunk stop"
systemctl start Splunkd
```

- Replace `splunk-9.0.x.x86_64.rpm` with the exact downloaded filename (on RHEL 7, substitute `yum localupdate -y`).
- Running `chown -R splunk:splunk /opt/splunk` after each RPM upgrade prevents any `root`-owned files from blocking service startup.
- After `9.0.x` starts, confirm the storage engine shows `wiredTiger` rather than `mmapv1` (run `splunk migrate migrate-kvstore` as `splunk` if prompted).
- Confirm automatic standalone conversion to MongoDB `4.2` finishes before moving on, following the [KV store migration docs](https://splunk.com) if needed.

## Step 4: Hop 2 — Upgrade `9.0.x` to `9.2.x`

```bash
systemctl stop Splunkd
dnf upgrade -y ./splunk-9.2.x.x86_64.rpm
chown -R splunk:splunk /opt/splunk
su - splunk -c "/opt/splunk/bin/splunk start --accept-license --answer-yes"
su - splunk -c "/opt/splunk/bin/splunk stop"
systemctl start Splunkd
```

- Verify `splunk show kvstore-status` reports ready on `4.2` with `wiredTiger` before stepping to `9.4.x`.

## Step 5: Hop 3 — Upgrade `9.2.x` to `9.4.x` (MongoDB `7.0`)

```bash
systemctl stop Splunkd
dnf upgrade -y ./splunk-9.4.x.x86_64.rpm
chown -R splunk:splunk /opt/splunk
su - splunk -c "/opt/splunk/bin/splunk start --accept-license --answer-yes"
su - splunk -c "/opt/splunk/bin/splunk stop"
systemctl start Splunkd
```

- Standalone `9.4.x` begins upgrading the KV store from `4.2` to `7.0` automatically `60` seconds after startup unless `kvstoreUpgradeOnStartupEnabled = false` is set under `[kvstore]`.
- Avoid heavy KV store writes while the `7.0` conversion runs.
- Confirm `rpm -q splunk` and `/opt/splunk/bin/splunk version` report `9.4.x`, and `/opt/splunk/bin/splunk show kvstore-status` shows `7.0` and ready.
- If `mongod.log` reports an incompatible `WiredTiger` file version, review the [Cisco Mongo recovery note](https://cisco.com) to run a dry run and trigger `start-standalone-upgrade kvstore -version 7.0` manually.

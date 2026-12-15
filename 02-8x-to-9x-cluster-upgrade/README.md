# Splunk Enterprise 8.x to 9.x All-in-One Upgrade Runbook

Complete copy-paste runbook covering every supported **Splunk Enterprise `8.x` → `9.x` upgrade path** (`8.0.x`, `8.1.x`, and `8.2.x` targeting `9.0.x`, `9.1.x`, `9.2.x`, `9.3.x`, or `9.4.x`) across all four deployment tiers on RHEL and RHEL-compatible hosts (**Rocky Linux**, **AlmaLinux**, **Oracle Linux**, **CentOS**, and **Amazon Linux**).

## 1. Supported Upgrade Paths & Required Hops

Pick the row matching your current `8.x` version and target `9.x` release before running any commands:

| Starting Version | Target Version | Required Hop Sequence | Target KV Store Engine & Version |
| :--- | :--- | :--- | :--- |
| `8.0.x` | `9.0.x` | `8.0.x` → `8.2.x` → `9.0.x` | `wiredTiger` / MongoDB `4.2.x` |
| `8.0.x` | `9.1.x`–`9.3.x` | `8.0.x` → `8.2.x` → `9.1.x`–`9.3.x` | `wiredTiger` / MongoDB `4.2.x` |
| `8.0.x` | `9.4.x` | `8.0.x` → `8.2.x` → `9.3.x` → `9.4.x` | `wiredTiger` / MongoDB `7.0.x` |
| `8.1.x` | `9.0.x` | Direct (`8.1.x` → `9.0.x`) | `wiredTiger` / MongoDB `4.2.x` |
| `8.1.x` | `9.1.x`–`9.3.x` | `8.1.x` → `8.2.x` → `9.1.x`–`9.3.x` | `wiredTiger` / MongoDB `4.2.x` |
| `8.1.x` | `9.4.x` | `8.1.x` → `8.2.x` → `9.3.x` → `9.4.x` | `wiredTiger` / MongoDB `7.0.x` |
| `8.2.x` | `9.0.x`–`9.3.x` | Direct (`8.2.x` → `9.0.x`–`9.3.x`) | `wiredTiger` / MongoDB `4.2.x` |
| `8.2.x` | `9.4.x` | `8.2.x` → `9.3.x` → `9.4.x` | `wiredTiger` / MongoDB `7.0.x` |

> **Hop rule:** Complete all four tiers on each intermediate hop and verify cluster health and KV store status before starting the next hop.

## 2. Pre-Upgrade Checklist & Version-Specific Checks

Run these checks before touching any node:

```bash
# 1. Confirm current Splunk version and KV store status (as splunk)
/opt/splunk/bin/splunk version
/opt/splunk/bin/splunk show kvstore-status --verbose

# 2. Check free disk space (ensure >50% free on KV store partition before 4.2 or 7.0 migration)
df -h /opt/splunk/var/lib/splunk/kvstore

# 3. Required ONLY when targeting 9.4.x (MongoDB 7.0 requires AVX CPU support)
lscpu | grep -i avx

# 4. Back up /opt/splunk/etc and KV store on CM, SH, and KV-enabled HFs
tar -czf /tmp/splunk-etc-backup-(hostname)-(date +%Y%m%d).tar.gz -C /opt/splunk etc
/opt/splunk/bin/splunk backup kvstore
```

- **Non-UTF-8 locales targeting `9.1.x`:** Export `export PYTHONUTF8=1` in the shell before starting Splunk during the upgrade.
- **Mixed `8.x` / `9.x` window:** Keep `master_uri` in `server.conf` on any node still running `8.x` (`8.x` does not recognize `manager_uri`). Use whichever single cluster bundle directory already holds your configs (`etc/master-apps/` or `etc/manager-apps/`)—never split configs across both.
- **Custom KV store TLS certificates targeting `9.4.x`:** Verify leaf certificates include both `clientAuth` and `serverAuth` in `extendedKeyUsage` before hopping from `9.3.x` to `9.4.x`.
- **`systemd`-managed hosts:** If Splunk runs under `systemd` (`Splunkd.service`), stop and start with `systemctl stop Splunkd` / `systemctl start Splunkd`, running the first post-upgrade license acceptance (`--accept-license --answer-yes`) once as the `splunk` user before handing control back to `systemd`.
- **Package format variation:** Replace `rpm -Uvh <splunk.rpm>` with `tar -zxf <splunk.tgz> -C /opt` if deploying from `.tgz` archives, followed by `chown -R splunk:splunk /opt/splunk`.

## 3. Tier Upgrade Order

| Order | Tier | Notes |
| :--- | :--- | :--- |
| 1 | Cluster Manager (CM), Deployment Server (DS), License Manager (LM) | Upgrade management nodes first (if separated, upgrade LM before CM) |
| 2 | Search Heads (Standalone or Search Head Cluster) | Standalone migrates locally; SHC migrates once from the captain |
| 3 | Indexer Cluster Peers | Disable KV store on peers unless an add-on on indexers requires it |
| 4 | Heavy Forwarders (HFs) | Keep KV store enabled only on HFs running KV-dependent add-ons (e.g., DB Connect) |

---

## 4. Tier 1: Cluster Manager (CM), Deployment Server (DS), and License Manager (LM)

Run on each management host:

```bash
# As splunk
/opt/splunk/bin/splunk stop

# As root: upgrade package and preserve splunk:splunk ownership
rpm -Uvh <splunk-target.rpm>
chown -R splunk:splunk /opt/splunk

# ONLY if startup fails due to an expired or default self-signed server.pem
# (Do NOT rename custom CA-signed certificates)
# mv /opt/splunk/etc/auth/server.pem /opt/splunk/etc/auth/old_server.pem

# As splunk: accept license and start once
/opt/splunk/bin/splunk start --accept-license --answer-yes

# Inspect KV store engine and serverVersion
/opt/splunk/bin/splunk show kvstore-status --verbose
```

### Tier 1 KV Store Variations by Target Hop

- **Intermediate hop to `8.2.x` (from `8.0.x` or `8.1.x`):** Migrate from `mmapv1` to `wiredTiger` before moving to `9.x`:
  ```bash
  /opt/splunk/bin/splunk migrate kvstore-storage-engine --target-engine wiredTiger
  /opt/splunk/bin/splunk restart
  /opt/splunk/bin/splunk show kvstore-status --verbose
  ```
- **Hop to `9.0.x`–`9.3.x`:** Confirm `storageEngine : wiredTiger` and `serverVersion : 4.2.x`. If still on `mmapv1` or `< 4.2.x`, run the manual fallback:
  ```bash
  /opt/splunk/bin/splunk stop
  /opt/splunk/bin/splunk migrate kvstore-storage-engine --target-engine wiredTiger
  /opt/splunk/bin/splunk migrate migrate-kvstore
  /opt/splunk/bin/splunk start
  /opt/splunk/bin/splunk show kvstore-status --verbose
  ```
- **Hop to `9.4.x` (from `9.3.x` with healthy KV store `4.2.x`):** Wait at least 60 seconds after startup for automatic upgrade to MongoDB `7.0.x`, then verify `serverVersion : 7.0.x` with `/opt/splunk/bin/splunk show kvstore-status --verbose`.

### Disable Unused Bundled Apps (`9.0.x`–`9.4.x` Only)

Skip this block on the intermediate `8.2.x` hop (`splunk_assist` is not bundled in `8.x`):

```bash
/opt/splunk/bin/splunk disable app splunk_secure_gateway
/opt/splunk/bin/splunk disable app splunk_assist
/opt/splunk/bin/splunk restart
```

---

## 5. Tier 2: Search Heads (Standalone & Search Head Cluster)

### Variation A: Standalone Search Head

Run the exact same package, ownership, first-start, KV store variation, and app-disable commands from **Section 4** on each standalone Search Head.

### Variation B: Search Head Cluster (SHC)

1. Upgrade every SHC member with the package, `chown`, `--accept-license --answer-yes`, and (on `9.x`) app-disable steps from **Section 4**. Do **not** run `splunk migrate migrate-kvstore` on individual SHC members.
2. Run the cluster KV store action matching your target hop from the **SHC captain**:
   - **Intermediate hop to `8.2.x` (if still on `mmapv1`):** Trigger WiredTiger migration via the captain REST endpoint and monitor until all members report `wiredTiger`:
     ```bash
     curl -ku admin:<password> -X POST https://localhost:8089/services/shcluster/captain/kvmigrate/start
     /opt/splunk/bin/splunk show kvstore-status --verbose
     ```
   - **Hop to `9.0.x`–`9.3.x` (once all members are on `wiredTiger`):**
     ```bash
     /opt/splunk/bin/splunk start-shcluster-upgrade kvstore -version 4.2 -isDryRun true
     /opt/splunk/bin/splunk start-shcluster-upgrade kvstore -version 4.2
     /opt/splunk/bin/splunk show kvstore-status --verbose
     ```
   - **Hop to `9.4.x` (from `9.3.x` with all members on `4.2.x`):** Once every SHC member reaches `9.4.x`, Splunk automatically upgrades the SHC KV store to `7.0.x` after 60 seconds. Confirm `serverVersion : 7.0.x` across all members with `/opt/splunk/bin/splunk show kvstore-status --verbose`.

---

## 6. Tier 3: Indexer Cluster Peers

### 6.1 Disable KV Store on Peers & Enable Maintenance Mode (On CM)

Skip the `[kvstore]` stanza only if an indexer peer runs a custom modular input or add-on that requires KV store. Replace `master-apps` with `manager-apps` if your CM already uses the `9.x` directory name:

```bash
cat <<'EOF' >> /opt/splunk/etc/master-apps/_cluster/local/server.conf
[kvstore]
disabled = true
EOF

/opt/splunk/bin/splunk validate cluster-bundle
/opt/splunk/bin/splunk apply cluster-bundle --answer-yes

# Enable maintenance mode and verify output is 1
/opt/splunk/bin/splunk enable maintenance-mode
/opt/splunk/bin/splunk show maintenance-mode
```

### 6.2 Upgrade Each Indexer Peer

Run on each peer node:

```bash
# As splunk
/opt/splunk/bin/splunk stop

# As root
rpm -Uvh <splunk-target.rpm>
chown -R splunk:splunk /opt/splunk

# As splunk
/opt/splunk/bin/splunk start --accept-license --answer-yes

# On 9.x hops only (skip on intermediate 8.2.x hop)
/opt/splunk/bin/splunk disable app splunk_secure_gateway
/opt/splunk/bin/splunk disable app splunk_assist
/opt/splunk/bin/splunk restart
```

### 6.3 Disable Maintenance Mode (On CM)

Once all peers rejoin and report `Up` on the Cluster Manager:

```bash
/opt/splunk/bin/splunk disable maintenance-mode
/opt/splunk/bin/splunk show maintenance-mode
```

Confirm `show maintenance-mode` returns `0`.

---

## 7. Tier 4: Heavy Forwarders (HFs)

- **HF running KV-store-dependent add-ons (e.g., DB Connect):** Run the exact same package, ownership, first-start, KV store variation, and app-disable commands from **Section 4**.
- **Forwarding-only HF (no KV store dependency):** Upgrade using **Section 4**, skip manual KV store migration, and disable KV store locally:

```bash
cat <<'EOF' >> /opt/splunk/etc/system/local/server.conf
[kvstore]
disabled = true
EOF

/opt/splunk/bin/splunk restart
```

## 8. Post-Upgrade Verification

Run across every upgraded tier after each hop:

```bash
# Confirm installed Splunk version
/opt/splunk/bin/splunk version

# Confirm KV store engine and serverVersion (4.2.x on 9.0-9.3; 7.0.x on 9.4)
/opt/splunk/bin/splunk show kvstore-status --verbose

# Inspect recent startup warnings or errors
grep -iE "ERROR|WARN" /opt/splunk/var/log/splunk/splunkd.log | tail -n 30
```

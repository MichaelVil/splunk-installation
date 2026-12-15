# Splunk Enterprise 8.x to 9.x Upgrade Runbook

Step-by-step copy-paste runbook for upgrading a distributed **Splunk Enterprise 8.x** deployment to **9.x** on RHEL and RHEL-compatible hosts (**Rocky Linux**, **AlmaLinux**, **Oracle Linux**, **CentOS**, and **Amazon Linux**).

## Upgrade Order & Prerequisites

Upgrade tiers in this exact sequence so management and search components understand the newer protocol before indexers and forwarders upgrade:

| Order | Tier | Notes |
| :--- | :--- | :--- |
| 1 | Cluster Manager (CM), Deployment Server (DS), License Manager (LM) | Upgrade management nodes first |
| 2 | Search Heads (Standalone or Search Head Cluster) | Upgrade SHC MongoDB to `4.2` once from the captain |
| 3 | Indexer Cluster Peers | Disable KV store via bundle before upgrading peers |
| 4 | Heavy Forwarders (HFs) | Disable KV store if no add-on on the HF requires it |

- Back up `/opt/splunk/etc` and take a KV store backup (`splunk backup kvstore`) on Search Heads and management nodes before starting.
- Run Splunk CLI commands as the `splunk` user and package/ownership commands (`rpm`, `chown`) as `root`.
- If Splunk is managed by `systemd`, replace `splunk stop` / `splunk start` / `splunk restart` with `systemctl stop Splunkd` / `systemctl start Splunkd` / `systemctl restart Splunkd` (run first-time license acceptance as `splunk` before starting via `systemd`).

## 1. Cluster Manager (CM), Deployment Server (DS), and License Manager (LM)

Run on each management host:

```bash
# As splunk
/opt/splunk/bin/splunk stop

# As root: upgrade RPM and verify splunk:splunk ownership
rpm -Uvh <splunk-9.x.rpm>
chown -R splunk:splunk /opt/splunk

# ONLY if startup fails due to an expired or default self-signed server.pem
# (Do NOT rename custom CA-signed certificates)
# mv /opt/splunk/etc/auth/server.pem /opt/splunk/etc/auth/old_server.pem

# As splunk: accept license and start once (triggers automatic standalone KV store migration)
/opt/splunk/bin/splunk start --accept-license --answer-yes

# Verify storageEngine is wiredTiger and serverVersion is 4.2.x
/opt/splunk/bin/splunk show kvstore-status --verbose
```

If `show kvstore-status --verbose` still shows `mmapv1` or a MongoDB version earlier than `4.2.x` on a standalone node, run the manual fallback:

```bash
/opt/splunk/bin/splunk stop
/opt/splunk/bin/splunk migrate kvstore-storage-engine --target-engine wiredTiger
/opt/splunk/bin/splunk migrate migrate-kvstore
/opt/splunk/bin/splunk start
/opt/splunk/bin/splunk show kvstore-status --verbose
```

Disable unused built-in apps if your environment does not use them:

```bash
/opt/splunk/bin/splunk disable app splunk_secure_gateway
/opt/splunk/bin/splunk disable app splunk_assist
/opt/splunk/bin/splunk restart
```

## 2. Search Heads (Standalone & SHC)

### Standalone Search Head

Run the exact same procedure from **Section 1** on each standalone Search Head.

### Search Head Cluster (SHC)

1. Upgrade each SHC member using the package, ownership, license acceptance (`--accept-license --answer-yes`), and app-disable steps from **Section 1**. Do **not** run `splunk migrate migrate-kvstore` individually on SHC members.
2. Confirm WiredTiger is active across all members, then run the cluster-wide KV store upgrade once from the **SHC captain**:

```bash
/opt/splunk/bin/splunk start-shcluster-upgrade kvstore -version 4.2 -isDryRun true
/opt/splunk/bin/splunk start-shcluster-upgrade kvstore -version 4.2
/opt/splunk/bin/splunk show kvstore-status --verbose
```

## 3. Indexer Cluster (Peers)

### 3.1 Disable KV Store on Peers & Enable Maintenance Mode (On CM)

Skip the `[kvstore]` stanza only if an indexer peer runs a custom modular input or add-on that requires KV store. Use your existing single bundle path (`etc/manager-apps/` in 9.x or legacy `etc/master-apps/`—do not split configs across both):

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

### 3.2 Upgrade Each Indexer Peer

Run on each peer node:

```bash
# As splunk
/opt/splunk/bin/splunk stop

# As root
rpm -Uvh <splunk-9.x.rpm>
chown -R splunk:splunk /opt/splunk

# As splunk
/opt/splunk/bin/splunk start --accept-license --answer-yes
/opt/splunk/bin/splunk disable app splunk_secure_gateway
/opt/splunk/bin/splunk disable app splunk_assist
/opt/splunk/bin/splunk restart
```

### 3.3 Disable Maintenance Mode (On CM)

After all indexer peers rejoin and report healthy status on the Cluster Manager:

```bash
/opt/splunk/bin/splunk disable maintenance-mode
/opt/splunk/bin/splunk show maintenance-mode
```

Confirm `show maintenance-mode` returns `0`.

## 4. Heavy Forwarders (HFs)

Run the same procedure from **Section 1** on each Heavy Forwarder. If an HF only forwards data and does not run add-ons requiring KV store (such as DB Connect), disable KV store locally:

```bash
cat <<'EOF' >> /opt/splunk/etc/system/local/server.conf
[kvstore]
disabled = true
EOF

/opt/splunk/bin/splunk restart
```

## Post-Upgrade Verification

```bash
# Confirm installed Splunk version
/opt/splunk/bin/splunk version

# Confirm KV store engine (wiredTiger) and version (4.2.x) on CM, SH, and KV-enabled HFs
/opt/splunk/bin/splunk show kvstore-status --verbose

# Check startup errors
grep -iE "ERROR|WARN" /opt/splunk/var/log/splunk/splunkd.log | tail -n 30
```

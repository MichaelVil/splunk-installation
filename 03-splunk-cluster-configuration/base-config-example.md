# Splunk Enterprise Cluster Setup Runbook (CM + 3 Indexers + 3 SHC + 1 HF + 2 UFs)

Copy-paste lab/baseline runbook for Splunk `9.x` on RHEL and RHEL derivatives. Run Splunk CLI commands as the `splunk` user (if managed by `systemd`, substitute `systemctl restart Splunkd` for `splunk restart`, or `SplunkForwarder` on the UF).

## Topology & Variables

| Role | Hostname | IP | Data Route |
| :--- | :--- | :--- | :--- |
| Cluster Manager / License Manager / Deployer / DS / MC | `splnk-cmng` | `192.168.56.14` | Management |
| Indexer 1 | `splnk-idx1` | `192.168.56.11` | Receives on `9997/tcp` |
| Indexer 2 | `splnk-idx2` | `192.168.56.12` | Receives on `9997/tcp` |
| Indexer 3 | `splnk-idx3` | `192.168.56.13` | Receives on `9997/tcp` |
| Search Head 1 | `splnk-sh1` | `192.168.56.21` | Searches indexers |
| Search Head 2 | `splnk-sh2` | `192.168.56.22` | Searches indexers |
| Search Head 3 | `splnk-sh3` | `192.168.56.23` | Searches indexers |
| Heavy Forwarder 1 | `splnk-hf1` | `192.168.56.30` | Receives on `9997/tcp`, forwards via Indexer Discovery |
| Universal Forwarder 1 | `splnk-uf1` | `192.168.56.31` | Direct to indexers via Indexer Discovery |
| Universal Forwarder 2 | `splnk-uf2` | `192.168.56.32` | Routed through `splnk-hf1` (`192.168.56.30:9997`) |

- **Admin credentials:** `admin` / `passw0rd`
- **Indexer Cluster label:** `idx_label`
- **Replication factor:** `replication_factor = 3`, `search_factor = 2`
- **Search Head Cluster label:** `sh_label`
- **Cluster / Indexer Discovery `pass4SymmKey`:** `secret` *(use distinct strong secrets in production)*

## 1. Cluster Manager, License Manager & Indexer Discovery (`splnk-cmng`)

```bash
# Install Enterprise license (or place .lic in /opt/splunk/etc/licenses/enterprise/)
/opt/splunk/bin/splunk add licenses /path/to/enterprise.lic -auth admin:passw0rd

# Initialize Cluster Manager (RF=3, SF=2)
cat <<'EOF' >> /opt/splunk/etc/system/local/server.conf
[clustering]
mode = manager
replication_factor = 3
search_factor = 2
pass4SymmKey = secret
cluster_label = idx_label
EOF

# Enable Indexer Discovery for forwarders
cat <<'EOF' >> /opt/splunk/etc/system/local/inputs.conf
[indexer_discovery]
pass4SymmKey = secret
EOF

/opt/splunk/bin/splunk restart
```

## 2. Indexer Cluster Peers (`splnk-idx1`, `splnk-idx2`, `splnk-idx3`)

Run on each indexer:

```bash
# Disable Splunk Web on indexers
/opt/splunk/bin/splunk disable webserver -auth admin:passw0rd

# Point peer to License Manager and join Indexer Cluster with replication port 9887 via server.conf
cat <<'EOF' >> /opt/splunk/etc/system/local/server.conf
[license]
manager_uri = https://192.168.56.14:8089

[clustering]
mode = peer
manager_uri = https://192.168.56.14:8089
pass4SymmKey = secret

[replication_port://9887]
EOF

/opt/splunk/bin/splunk restart
```

## 3. Base Indexer Bundle: Receiving Port & Indexes (`splnk-cmng`)

Manage `9997/tcp` receiving and index definitions centrally via `manager-apps` (use `master-apps` only on legacy `8.x` deployments):

```bash
mkdir -p /opt/splunk/etc/manager-apps/base_indexes/local

cat <<'EOF' > /opt/splunk/etc/manager-apps/base_indexes/local/inputs.conf
[splunktcp://9997]
disabled = 0
EOF

cat <<'EOF' > /opt/splunk/etc/manager-apps/base_indexes/local/indexes.conf
[my_index]
homePath = \$SPLUNK_DB/my_index/db
coldPath = \$SPLUNK_DB/my_index/colddb
thawedPath = \$SPLUNK_DB/my_index/thaweddb
maxTotalDataSizeMB = 750000
maxDataSize = auto_high_volume
maxHotBuckets = 10
repFactor = auto
EOF

# Validate and push bundle to all indexer peers
/opt/splunk/bin/splunk validate cluster-bundle --check-restart -auth admin:passw0rd
/opt/splunk/bin/splunk show cluster-bundle-status -auth admin:passw0rd
/opt/splunk/bin/splunk apply cluster-bundle --answer-yes -auth admin:passw0rd
```

## 4. Search Head Cluster & Deployer (`splnk-sh1`, `splnk-sh2`, `splnk-sh3`)

With 3 Search Heads (`splnk-sh1`, `splnk-sh2`, `splnk-sh3`), Raft quorum is satisfied for automatic dynamic captain election.

### 4.1 Configure Deployer (`splnk-cmng`)

```bash
cat <<'EOF' >> /opt/splunk/etc/system/local/server.conf
[shclustering]
pass4SymmKey = secret
shcluster_label = sh_label
EOF

/opt/splunk/bin/splunk restart
```

### 4.2 Initialize Each SHC Member & Connect to Indexer Cluster

Run on each Search Head using its own IP (`192.168.56.21`, `192.168.56.22`, `192.168.56.23`):

```bash
cat <<EOF >> /opt/splunk/etc/system/local/server.conf
[license]
manager_uri = https://192.168.56.14:8089

[clustering]
mode = searchhead
manager_uri = https://192.168.56.14:8089
pass4SymmKey = secret

[replication_port://8181]

[shclustering]
disabled = 0
mgmt_uri = https://<SH IP>:8089
conf_deploy_fetch_url = https://192.168.56.14:8089
replication_factor = 3
pass4SymmKey = secret
shcluster_label = sh_label
EOF

/opt/splunk/bin/splunk restart
```

### 4.3 Bootstrap SHC Captain (`splnk-sh1`)

```bash
/opt/splunk/bin/splunk bootstrap shcluster-captain \
  -servers_list "https://192.168.56.21:8089,https://192.168.56.22:8089,https://192.168.56.23:8089" \
  -auth admin:passw0rd

/opt/splunk/bin/splunk show shcluster-status --verbose -auth admin:passw0rd
```

## 5. Deployment Server, Heavy Forwarder & Universal Forwarders (`splnk-cmng` + `splnk-hf1` + `splnk-uf1` + `splnk-uf2`)

### 5.1 Create & Map Forwarder Apps on Deployment Server (`splnk-cmng`)

```bash
# 1. Outputs app sending directly to indexers via Indexer Discovery (used by splnk-hf1 and splnk-uf1)
mkdir -p /opt/splunk/etc/deployment-apps/base_forwarder_outputs/local
cat <<'EOF' > /opt/splunk/etc/deployment-apps/base_forwarder_outputs/local/outputs.conf
[indexer_discovery:idx_cluster]
pass4SymmKey = secret
manager_uri = https://192.168.56.14:8089

[tcpout:idx_group]
indexerDiscovery = idx_cluster
useACK = true

[tcpout]
defaultGroup = idx_group
indexAndForward = false
EOF

# 2. Outputs app routing through Heavy Forwarder splnk-hf1 (used by splnk-uf2)
mkdir -p /opt/splunk/etc/deployment-apps/uf_via_hf_outputs/local
cat <<'EOF' > /opt/splunk/etc/deployment-apps/uf_via_hf_outputs/local/outputs.conf
[tcpout:hf_group]
server = 192.168.56.30:9997
useACK = true

[tcpout]
defaultGroup = hf_group
EOF

# 3. App for Linux syslog monitoring into my_index (used by splnk-uf1 and splnk-uf2)
mkdir -p /opt/splunk/etc/deployment-apps/linux_syslog_inputs/local
cat <<'EOF' > /opt/splunk/etc/deployment-apps/linux_syslog_inputs/local/inputs.conf
[monitor:///var/log/messages]
disabled = false
index = my_index
sourcetype = syslog
EOF

# 4. App for Heavy Forwarder receiving on 9997/tcp
mkdir -p /opt/splunk/etc/deployment-apps/base_hf_inputs/local
cat <<'EOF' > /opt/splunk/etc/deployment-apps/base_hf_inputs/local/inputs.conf
[splunktcp://9997]
disabled = 0
EOF

# 5. Map apps to splnk-hf1, splnk-uf1, and splnk-uf2 via serverclass.conf
cat <<'EOF' > /opt/splunk/etc/system/local/serverclass.conf
[serverClass:heavy_forwarders]
whitelist.0 = splnk-hf1

[serverClass:heavy_forwarders:app:base_forwarder_outputs]
restartSplunkd = true

[serverClass:heavy_forwarders:app:base_hf_inputs]
restartSplunkd = true

[serverClass:linux_ufs_direct]
whitelist.0 = splnk-uf1

[serverClass:linux_ufs_direct:app:base_forwarder_outputs]
restartSplunkd = true

[serverClass:linux_ufs_direct:app:linux_syslog_inputs]
restartSplunkd = true

[serverClass:linux_ufs_via_hf]
whitelist.0 = splnk-uf2

[serverClass:linux_ufs_via_hf:app:uf_via_hf_outputs]
restartSplunkd = true

[serverClass:linux_ufs_via_hf:app:linux_syslog_inputs]
restartSplunkd = true
EOF

# 6. Reload Deployment Server
/opt/splunk/bin/splunk reload deploy-server -auth admin:passw0rd
```

### 5.2 Connect Heavy Forwarder `splnk-hf1` (`192.168.56.30`)

Run on `splnk-hf1` (full Splunk Enterprise instance forwarding to the indexer cluster without storing local buckets):

```bash
rm -f /opt/splunk/etc/system/local/outputs.conf \
      /opt/splunk/etc/system/local/inputs.conf

cat <<'EOF' >> /opt/splunk/etc/system/local/server.conf
[license]
manager_uri = https://192.168.56.14:8089
EOF

cat <<'EOF' > /opt/splunk/etc/system/local/deploymentclient.conf
[target-broker:deploymentServer]
targetUri = 192.168.56.14:8089
EOF

/opt/splunk/bin/splunk restart
```

### 5.3 Connect Universal Forwarders `splnk-uf1` (`192.168.56.31`) & `splnk-uf2` (`192.168.56.32`)

```bash
# Remove any local overrides so Deployment Server apps take effect cleanly
rm -f /opt/splunkforwarder/etc/system/local/outputs.conf \
      /opt/splunkforwarder/etc/system/local/inputs.conf

cat <<'EOF' > /opt/splunkforwarder/etc/system/local/deploymentclient.conf
[target-broker:deploymentServer]
targetUri = 192.168.56.14:8089
EOF

/opt/splunkforwarder/bin/splunk restart
```

## 6. Deploy SHC Apps from Deployer (`splnk-cmng`)

Place apps under `/opt/splunk/etc/shcluster/apps/<app-name>/` and push to any active SHC member:

```bash
/opt/splunk/bin/splunk apply shcluster-bundle --answer-yes -target https://192.168.56.21:8089 -auth admin:passw0rd
```

## References

### Adding Indexer to Cluster

Run on the new indexer (e.g., `splnk-idx4`):

```bash
cat <<'EOF' >> /opt/splunk/etc/system/local/web.conf
[settings]
startwebserver = 0
EOF

cat <<'EOF' >> /opt/splunk/etc/system/local/server.conf
[license]
manager_uri = https://192.168.56.14:8089

[clustering]
mode = peer
manager_uri = https://192.168.56.14:8089
pass4SymmKey = secret

[replication_port://9887]
EOF

/opt/splunk/bin/splunk restart
```

### Removing Indexer from Cluster

```bash
# 1. On the indexer being removed
/opt/splunk/bin/splunk offline --enforce-counts -auth admin:passw0rd

# 2. On splnk-cmng after the peer is offline
/opt/splunk/bin/splunk remove cluster-peers -peers <guid> -auth admin:passw0rd
```

### Adding SH to Cluster

Run on the new Search Head (`splnk-sh4` | `192.168.56.24`):

```bash
cat <<'EOF' >> /opt/splunk/etc/system/local/server.conf
[license]
manager_uri = https://192.168.56.14:8089

[clustering]
mode = searchhead
manager_uri = https://192.168.56.14:8089
pass4SymmKey = secret

[replication_port://8181]

[shclustering]
disabled = 0
mgmt_uri = https://192.168.56.24:8089
conf_deploy_fetch_url = https://192.168.56.14:8089
replication_factor = 3
pass4SymmKey = secret
shcluster_label = sh_label
EOF

/opt/splunk/bin/splunk restart

# Register splnk-sh4 with the active dynamic SHC quorum
/opt/splunk/bin/splunk add shcluster-member -current_member_uri https://192.168.56.21:8089 -auth admin:passw0rd
```

### Removing SH from Cluster

```bash
# Run on the member being removed (or pass -mgmt_uri https://<ip>:8089 from another member)
/opt/splunk/bin/splunk remove shcluster-member -auth admin:passw0rd
/opt/splunk/bin/splunk disable shcluster-config -auth admin:passw0rd
/opt/splunk/bin/splunk stop
/opt/splunk/bin/splunk clean kvstore --cluster
```

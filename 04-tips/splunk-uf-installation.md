# Splunk Universal Forwarder — Installation & Initial Configuration

A standardized procedure for installing and configuring the **Splunk Universal Forwarder (UF)** on RHEL and RHEL-derivative Linux hosts using dedicated configuration apps (`outputs.conf` and `deploymentclient.conf`).

---

## 1. Verify Network Connectivity

Confirm the host can reach the receiving Indexer/Heavy Forwarder (`9997`) and Deployment Server (`8089`) before installing:

```bash
# Test receiving port (Indexer / Heavy Forwarder)
telnet <INDEXER_OR_HF_IP> 9997

# Test management port (Deployment Server)
telnet <DEPLOYMENT_SERVER_IP> 8089
```

---

## 2. Create Dedicated Service User & Install RPM

Create a non-root `splunk` account and install the Universal Forwarder RPM package:

```bash
# Create service group and user
sudo groupadd -r splunk
sudo useradd -r -g splunk -d /opt/splunkforwarder -s /sbin/nologin splunk

# Install the Universal Forwarder RPM
sudo rpm -ivh splunkforwarder-<VERSION>-linux-x86_64.rpm

# Set directory ownership
sudo chown -R splunk:splunk /opt/splunkforwarder
```

---

## 3. Initialize Splunk & Set Admin Password Interactively

Start Splunk once under the `splunk` user to accept the license and set the admin password (8+ characters) interactively, then stop it before enabling `systemd`:

```bash
sudo -u splunk /opt/splunkforwarder/bin/splunk start --accept-license --answer-yes
sudo -u splunk /opt/splunkforwarder/bin/splunk stop
```

---

## 4. Enable `systemd` Boot-Start

Configure the forwarder to run automatically at boot under `splunk:splunk`:

```bash
sudo /opt/splunkforwarder/bin/splunk enable boot-start -systemd-managed 1 -user splunk -group splunk
sudo systemctl daemon-reload
sudo systemctl enable SplunkForwarder.service
```

---

## 5. Create Configuration Apps (`outputs.conf` & `deploymentclient.conf`)

Organize forwarding and deployment client settings inside dedicated apps under `/opt/splunkforwarder/etc/apps/` rather than `etc/system/local/`:

### Create App Directories
```bash
sudo mkdir -p /opt/splunkforwarder/etc/apps/org_all_outputs/local && \
sudo mkdir -p /opt/splunkforwarder/etc/apps/org_all_deploymentclient/local
```

### Configure `outputs.conf`
* **Single Indexer / Heavy Forwarder:**
  ```bash
  sudo tee /opt/splunkforwarder/etc/apps/org_all_outputs/local/outputs.conf > /dev/null << 'ENDOUT'
  [tcpout]
  defaultGroup = default-autolb-group

  [tcpout-server://<INDEXER_OR_HF_IP>:9997]

  [tcpout:default-autolb-group]
  disabled = false
  server = <INDEXER_OR_HF_IP>:9997
  ENDOUT
  ```

* **Multiple Load-Balanced Indexers (Optional Alternative):**
  ```bash
  sudo tee /opt/splunkforwarder/etc/apps/org_all_outputs/local/outputs.conf > /dev/null << 'ENDOUT'
  [tcpout]
  defaultGroup = default-autolb-group

  [tcpout:default-autolb-group]
  disabled = false
  #autoLBFrequency = 60
  #forceTimebasedAutoLB = true
  server = <INDEXER_1_IP>:9997,<INDEXER_2_IP>:9997
  ENDOUT
  ```

### Configure `deploymentclient.conf`
```bash
sudo tee /opt/splunkforwarder/etc/apps/org_all_deploymentclient/local/deploymentclient.conf > /dev/null << 'ENDDS'
[target-broker:deploymentServer]
targetUri = <DEPLOYMENT_SERVER_IP>:8089

[deployment-client]
disabled = false
ENDDS
```

---

## 6. Set Ownership & Start Service

Apply `splunk:splunk` ownership to the newly created app directories and start the forwarder:

```bash
sudo chown -R splunk:splunk /opt/splunkforwarder/
sudo systemctl start SplunkForwarder.service
```

---

## 7. Verify Installation & Forwarding

Confirm the service is running as `splunk` and communicating properly:

```bash
# Check systemd service status
sudo systemctl status SplunkForwarder.service

# Confirm active forwarding connection
sudo -u splunk /opt/splunkforwarder/bin/splunk list forward-server

# Check splunkd.log for any connection or deployment client errors
grep -iE "error|warn|TcpOutputProc|DC:DeploymentClient" /opt/splunkforwarder/var/log/splunk/splunkd.log | tail -n 20
```

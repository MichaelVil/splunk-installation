# RHEL & RHEL-Derivative OS Preparation and Splunk Installation Guide

Runbook for preparing **Red Hat Enterprise Linux (RHEL)** and RHEL-compatible distributions (**Rocky Linux**, **AlmaLinux**, **Oracle Linux**, **CentOS**, and **Amazon Linux**, versions 6–10) for **Splunk Enterprise** and **Splunk Universal Forwarder**, followed by installation and `systemd` service setup.

## Repository Structure & Checklist

```text
.
├── README.md
└── scripts/
    ├── create_splunk_user.sh
    ├── configure_splunk_sudo.sh
    ├── configure_splunk_ulimits.sh
    ├── disable_splunk_thp.sh
    ├── configure_selinux.sh
    └── configure_splunk_firewalld.sh
```

- [ ] `scripts/create_splunk_user.sh` — Create the `splunk` group, user, and target home directory
- [ ] `scripts/configure_splunk_sudo.sh` — *(Optional)* Grant validated `sudo` access via `/etc/sudoers.d/splunk`
- [ ] `scripts/configure_splunk_ulimits.sh` — Configure PAM `ulimit` thresholds and `systemd` drop-in limits
- [ ] `scripts/disable_splunk_thp.sh` — Disable Transparent Huge Pages (`enabled` and `defrag`) now and at boot
- [ ] `scripts/configure_selinux.sh` — Set SELinux to `permissive` (recommended) or `disabled`
- [ ] `scripts/configure_splunk_firewalld.sh` — *(Policy-dependent)* Open role-specific Splunk ports in `firewalld`

## Prerequisites & Execution Order

Run all steps as `root` and make the scripts executable first:

```bash
chmod +x scripts/create_splunk_user.sh \
         scripts/configure_splunk_sudo.sh \
         scripts/configure_splunk_ulimits.sh \
         scripts/disable_splunk_thp.sh \
         scripts/configure_selinux.sh \
         scripts/configure_splunk_firewalld.sh
```

| Order | Script / Step | Required | Purpose |
| :--- | :--- | :--- | :--- |
| 1 | `scripts/create_splunk_user.sh` | Yes | Creates the `splunk` group, user, and home directory before OS tuning |
| 2 | `scripts/configure_splunk_sudo.sh` | Optional | Grants validated `sudo` access via `/etc/sudoers.d/splunk` |
| 3 | `scripts/configure_splunk_ulimits.sh` | Yes | Sets PAM `ulimit` thresholds and `systemd` drop-in limits |
| 4 | `scripts/disable_splunk_thp.sh` | Yes | Disables Transparent Huge Pages (`enabled` and `defrag`) now and at boot |
| 5 | `scripts/configure_selinux.sh` | Yes | Sets SELinux to `permissive` (recommended) or `disabled` |
| 6 | `scripts/configure_splunk_firewalld.sh` | Policy-dependent | Opens role-specific Splunk ports in `firewalld` |
| 7 | Manual Install & Boot-Start | Yes | Extracts/installs Splunk, sets ownership, enables `systemd`, and starts it |

## Step 1: Create the `splunk` Group and User (`scripts/create_splunk_user.sh`)

```bash
# Default: auto-assigned system UID/GID (< 1000) and /opt/splunk home
./scripts/create_splunk_user.sh

# Universal Forwarder example
SPLUNK_HOME=/opt/splunkforwarder ./scripts/create_splunk_user.sh

# Shared NFS storage example (consistent UID/GID across nodes)
SPLUNK_UID=5000 SPLUNK_GID=5000 ./scripts/create_splunk_user.sh
```

- Running Splunk as a dedicated non-root user limits blast radius if a search command, script, or input is compromised.
- `.tgz` archives do not create a user or group automatically; creating `splunk:splunk` before running `configure_splunk_ulimits.sh` lets the `ulimit` script detect the `splunk` account on the first pass.
- Using `-r` by default allocates a system UID/GID below `1000`, avoiding collisions with the first interactive OS user (`1000`) created during RHEL setup, while `SPLUNK_UID` and `SPLUNK_GID` align numeric ownership across shared NFS mounts.
- Using `-M` skips copying `/etc/skel` dotfiles into `$SPLUNK_HOME`.

## Step 2: Grant `sudo` Privileges (`scripts/configure_splunk_sudo.sh`) *(Optional)*

```bash
./scripts/configure_splunk_sudo.sh
```

- Skip this step if internal security policy prohibits giving service accounts full `sudo` privileges.
- When `sudo` is required, writing `splunk ALL=(ALL:ALL) ALL` to `/etc/sudoers.d/splunk` matches editing `/etc/sudoers` directly without risking syntax lockouts or OS-upgrade conflicts.
- The script validates the staged file with `visudo -cf` and enforces `root:root` ownership with `0440` permissions.

## Step 3: Configure `ulimit` Thresholds (`scripts/configure_splunk_ulimits.sh`)

```bash
./scripts/configure_splunk_ulimits.sh
```

- Default RHEL open-file limits (`1024`) are too low and cause failed searches, dropped forwarder connections, and indexing errors under load.
- Linux PAM ignores the `*` wildcard in `/etc/security/limits.conf` for `root`, so the script explicitly sets `nofile 64000`, `nproc 16000`, `fsize unlimited`, and `data unlimited` for `root` and (when present) `splunk`.
- On RHEL 7–10 and derivatives, `systemd` ignores `/etc/security/limits.conf` for boot-managed services; re-running this step after `Splunkd.service` exists writes `/etc/systemd/system/Splunkd.service.d/limits.conf` (`LimitNOFILE=65536`, `LimitNPROC=16000`, `LimitDATA=infinity`, `LimitFSIZE=infinity`, `TasksMax=16000`) and reloads `systemd`.

## Step 4: Disable Transparent Huge Pages (`scripts/disable_splunk_thp.sh`)

```bash
./scripts/disable_splunk_thp.sh
```

- Active Transparent Huge Pages (THP) and THP defragmentation degrade indexing and search performance by at least 30%, add latency spikes, and interfere with `jemalloc` memory release.
- Runtime changes to `/sys/kernel/mm/transparent_hugepage/{enabled,defrag}` reset on reboot, and `/etc/rc.d/rc.local` is disabled by default on RHEL 7+ and races against `Splunkd.service` during boot.
- On `systemd` hosts (versions 7–10), the script installs `disable-thp.service` ordered `Before=Splunkd.service SplunkForwarder.service splunk.service` so `enabled` and `defrag` are set to `never` before Splunk launches; on version 6 hosts, it configures and marks `/etc/rc.d/rc.local` executable.
- If `tuned` is active, confirm after reboot that the active profile does not re-enable THP.

## Step 5: Configure SELinux Mode (`scripts/configure_selinux.sh`)

```bash
# Recommended default: logs AVC denials without blocking Splunk
./scripts/configure_selinux.sh permissive

# Only when mandated by internal policy (requires a host reboot)
./scripts/configure_selinux.sh disabled
```

- Splunk does not ship an official SELinux policy for modern RHEL releases, so `enforcing` mode frequently blocks startup, custom scripts, or non-standard ports without custom `semanage` and `audit2allow` policies.
- `permissive` mode keeps filesystem labels intact and logs denials to `/var/log/audit/audit.log` without blocking Splunk or requiring a full filesystem relabel if re-enabled later.
- On RHEL 9+ (including Rocky 9, AlmaLinux 9, and Oracle Linux 9), `SELINUX=disabled` in `/etc/selinux/config` alone is deprecated; when `disabled` is selected, the script also adds `selinux=0` to all kernels via `grubby`.

## Step 6: Open Role-Specific Ports in `firewalld` (`scripts/configure_splunk_firewalld.sh`)

```bash
# Supported roles: uf | hf | indexer | sh | shc | mgmt | standalone | port1/tcp,port2/tcp
./scripts/configure_splunk_firewalld.sh indexer
```

| Role Argument | Component | Permanent Ports Opened |
| :--- | :--- | :--- |
| `uf` | Universal Forwarder | `22/tcp`, `8089/tcp` |
| `hf` | Heavy Forwarder | `22/tcp`, `8000/tcp`, `8089/tcp`, `8088/tcp`, `9997/tcp` |
| `indexer` | Indexer / Clustered Peer | `22/tcp`, `8000/tcp`, `8089/tcp`, `8088/tcp`, `9997/tcp`, `9887/tcp`, `8080/tcp` |
| `sh` | Standalone Search Head | `22/tcp`, `8000/tcp`, `8089/tcp`, `8191/tcp` |
| `shc` | Search Head Cluster Member | `22/tcp`, `8000/tcp`, `8089/tcp`, `8191/tcp`, `8181/tcp`, `8080/tcp` |
| `mgmt` | Cluster Manager / License Manager / Deployer / DS / MC | `22/tcp`, `8000/tcp`, `8089/tcp`, `8191/tcp` |
| `standalone` | All-in-One Single Instance | `22/tcp`, `8000/tcp`, `8089/tcp`, `8088/tcp`, `9997/tcp`, `8191/tcp` |

- Opening only the ports required for each Splunk tier enforces least-privilege network access while keeping `22/tcp` open to prevent SSH lockout.
- Applying `--permanent` followed by `--reload` ensures firewall rules persist across reboots.

## Step 7: Install Splunk and Enable `systemd` Boot-Start

```bash
# 1a. Extract .tgz directly into /opt (run as root)
tar -zxvf splunk-<version>-linux-amd64.tgz -C /opt

# 1b. OR install from .rpm instead of .tgz
# dnf install -y ./splunk-<version>.x86_64.rpm

# 2. Set ownership to splunk:splunk
chown -R splunk:splunk /opt/splunk

# 3. Switch to a full login shell as splunk, accept license, and start once
su - splunk
/opt/splunk/bin/splunk start --accept-license
/opt/splunk/bin/splunk stop
exit

# 4. Back as root, enable systemd boot-start as the splunk user
/opt/splunk/bin/splunk enable boot-start -systemd-managed 1 -user splunk --accept-license

# 5. Re-run your ulimit script so Splunkd.service.d/limits.conf is created, then start via systemd
./scripts/configure_splunk_ulimits.sh
systemctl start Splunkd
systemctl status Splunkd
```

> **Note:** If you use the combined script instead of the standalone `ulimit` script, run `./configure_splunk_os.sh` in sub-step 5. For Universal Forwarder, replace `/opt/splunk` with `/opt/splunkforwarder` and `Splunkd` with `SplunkForwarder`.

- **1a / 1b:** `-C /opt` unpacks the archive into `/opt/splunk` regardless of your working directory; `dnf install -y` installs `.rpm` packages on RHEL 8–10 and derivatives.
- **2:** Setting `splunk:splunk` ownership before first start prevents `root`-owned files inside `/opt/splunk` from blocking the `splunk` user.
- **3:** `su - splunk` loads a full login shell (including PAM limits from `/etc/security/limits.conf`) instead of inheriting `root`'s environment, and stopping the manual process keeps ports `8000` and `8089` free for `systemd`.
- **4:** `-systemd-managed 1 -user splunk` creates a native `/etc/systemd/system/Splunkd.service` unit running as `splunk` rather than a legacy `/etc/init.d/splunk` wrapper.
- **5:** Re-running the `ulimit` script after `Splunkd.service` is created writes `/etc/systemd/system/Splunkd.service.d/limits.conf` and reloads `systemd` before launching `Splunkd`.

## Post-Install Verification

Reboot the host once so boot-time THP ordering, SELinux mode, and `systemd` startup take effect together, then verify:

```bash
# Confirm running splunkd process limits
cat /proc/$(pgrep -f "splunkd -p" | head -n 1)/limits

# Confirm THP enabled and defrag both show [never]
cat /sys/kernel/mm/transparent_hugepage/enabled /sys/kernel/mm/transparent_hugepage/defrag

# Confirm Splunk startup logs report expected ulimit and THP status
grep -iE "ulimit|transparent huge" /opt/splunk/var/log/splunk/splunkd.log | tail -n 20
```

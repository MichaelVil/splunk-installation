#!/usr/bin/env bash
# Script: configure_splunk_ulimits.sh
# Purpose: Configure recommended Splunk ulimit settings on RHEL/Linux systems

set -euo pipefail

# Ensure script is run as root
if [[ $EUID -ne 0 ]]; then
   echo "ERROR: This script must be run as root." >&2
   exit 1
fi

LIMITS_CONF="/etc/security/limits.conf"
BACKUP_SUFFIX=".bak.$(date +%Y%m%d_%H%M%S)"
SPLUNK_SERVICE="Splunkd.service"

echo "--- Starting Splunk ulimit configuration ---"

# 1. Backup and update /etc/security/limits.conf
cp -p "$LIMITS_CONF" "${LIMITS_CONF}${BACKUP_SUFFIX}"
echo "[OK] Backed up $LIMITS_CONF to ${LIMITS_CONF}${BACKUP_SUFFIX}"

# Remove any existing Splunk ulimit block managed by this script to keep it idempotent
sed -i '/# BEGIN SPLUNK ULIMITS/,/# END SPLUNK ULIMITS/d' "$LIMITS_CONF"

# Determine which users to configure (always root; include 'splunk' if the account exists)
USERS=("root")
if id "splunk" &>/dev/null; then
    USERS+=("splunk")
fi

{
    echo ""
    echo "# BEGIN SPLUNK ULIMITS"
    for user in "${USERS[@]}"; do
        cat <<EOF
${user}    soft    nofile    64000
${user}    hard    nofile    64000
${user}    soft    nproc     16000
${user}    hard    nproc     16000
${user}    soft    fsize     unlimited
${user}    hard    fsize     unlimited
${user}    soft    data      unlimited
${user}    hard    data      unlimited
EOF
    done
    echo "# END SPLUNK ULIMITS"
} >> "$LIMITS_CONF"

echo "[OK] Added ulimit rules to $LIMITS_CONF for user(s): ${USERS[*]}"

# 2. Check for overrides in /etc/security/limits.d/
if ls /etc/security/limits.d/*.conf &>/dev/null; then
    echo "[INFO] Checking /etc/security/limits.d/ for potential conflicting nproc/nofile rules:"
    grep -rnE "^(root|splunk|\*)[[:space:]]+(soft|hard)[[:space:]]+(nofile|nproc)" /etc/security/limits.d/ || echo "       No conflicting rules found."
fi

# 3. Configure systemd override if systemd is active and Splunkd.service exists
if command -v systemctl &>/dev/null && systemctl list-unit-files | grep -q "^${SPLUNK_SERVICE}"; then
    OVERRIDE_DIR="/etc/systemd/system/${SPLUNK_SERVICE}.d"
    OVERRIDE_FILE="${OVERRIDE_DIR}/limits.conf"

    mkdir -p "$OVERRIDE_DIR"
    cat <<EOF > "$OVERRIDE_FILE"
[Service]
LimitNOFILE=65536
LimitNPROC=16000
LimitDATA=infinity
LimitFSIZE=infinity
TasksMax=16000
EOF

    systemctl daemon-reload
    echo "[OK] Created systemd drop-in override at $OVERRIDE_FILE and reloaded daemon."
else
    echo "[INFO] $SPLUNK_SERVICE not found in systemd. Skipping systemd override."
    echo "       If using legacy /etc/init.d/splunk, ensure 'ulimit -n 64000' and 'ulimit -u 16000' are set inside it."
fi

echo ""
echo "--- Configuration Complete ---"
echo "Next steps:"
echo "1. Log out of your current SSH/shell session completely and log back in (for PAM limits to take effect)."
echo "2. Restart Splunk (e.g., 'systemctl restart Splunkd' or '/opt/splunk/bin/splunk restart')."
echo "3. Verify active limits with: cat /proc/\$(pgrep -f 'splunkd -p' | head -n 1)/limits"

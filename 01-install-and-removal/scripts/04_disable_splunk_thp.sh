#!/usr/bin/env bash
# Script: disable_splunk_thp.sh
# Purpose: Disable Transparent Huge Pages (THP) and defrag immediately and at boot
#          across RHEL and RHEL derivatives (Rocky, Alma, Oracle, CentOS, Amazon Linux).

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "ERROR: This script must be run as root." >&2
    exit 1
fi

apply_thp_now() {
    local found=0
    for f in /sys/kernel/mm/*transparent_hugepage/{enabled,defrag}; do
        if [[ -f "$f" ]]; then
            echo never > "$f"
            found=1
        fi
    done

    if [[ $found -eq 0 ]]; then
        echo "[WARN] No transparent_hugepage sysfs files found on this kernel."
    fi
}

if command -v systemctl &>/dev/null && [[ -d /run/systemd/system ]]; then
    THP_UNIT="/etc/systemd/system/disable-thp.service"

    cat <<'EOF' > "$THP_UNIT"
[Unit]
Description=Disable Transparent Huge Pages (THP) for Splunk
DefaultDependencies=no
After=sysinit.target local-fs.target
Before=Splunkd.service SplunkForwarder.service splunk.service

[Service]
Type=oneshot
ExecStart=/bin/sh -c 'for f in /sys/kernel/mm/*transparent_hugepage/{enabled,defrag}; do [ -f "$f" ] && echo never > "$f"; done'

[Install]
WantedBy=basic.target
EOF

    systemctl daemon-reload
    systemctl enable --now disable-thp.service
    echo "[OK] Created, enabled, and started $THP_UNIT"

    if command -v tuned-adm &>/dev/null && systemctl is-active --quiet tuned; then
        ACTIVE_PROFILE=$(tuned-adm active | awk -F': ' '{print $2}')
        echo "[NOTE] 'tuned' is active (profile: ${ACTIVE_PROFILE:-unknown})."
        echo "       Verify after reboot that tuned does not re-enable THP."
    fi
else
    RC_LOCAL="/etc/rc.d/rc.local"
    touch "$RC_LOCAL"
    chmod +x "$RC_LOCAL"
    sed -i '/# BEGIN SPLUNK THP/,/# END SPLUNK THP/d' "$RC_LOCAL"

    cat <<'EOF' >> "$RC_LOCAL"

# BEGIN SPLUNK THP
THP=$(find /sys/kernel/mm/ -name transparent_hugepage -type d | tail -n 1)
for SETTING in "enabled" "defrag"; do
    if [ -f "${THP}/${SETTING}" ]; then
        echo never > "${THP}/${SETTING}"
    fi
done
# END SPLUNK THP
EOF

    apply_thp_now
    echo "[OK] Updated $RC_LOCAL and applied THP settings immediately."
fi

echo ""
echo "Current THP Status:"
for f in /sys/kernel/mm/*transparent_hugepage/{enabled,defrag}; do
    [[ -f "$f" ]] && echo "  $f: $(cat "$f")"
done

#!/usr/bin/env bash
# Script: configure_selinux.sh
# Purpose: Set SELinux to 'permissive' or 'disabled' across RHEL and RHEL derivatives
#          (Rocky, Alma, Oracle, CentOS, Amazon Linux).

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "ERROR: This script must be run as root." >&2
    exit 1
fi

SELINUX_CONFIG="/etc/selinux/config"
BACKUP_SUFFIX=".bak.$(date +%Y%m%d_%H%M%S)"

if [[ ! -f "$SELINUX_CONFIG" ]]; then
    echo "ERROR: $SELINUX_CONFIG not found. SELinux may not be installed on this host." >&2
    exit 1
fi

# Determine target mode from CLI flag or interactive menu
MODE="${1:-}"
MODE=$(echo "$MODE" | tr '[:upper:]' '[:lower:]')

if [[ -z "$MODE" ]]; then
    echo "Current SELinux Status: $(getenforce 2>/dev/null || echo 'Unknown')"
    echo ""
    echo "Select the desired SELinux mode:"
    echo "  1) permissive  (Recommended: logs warnings without blocking Splunk; no reboot required)"
    echo "  2) disabled    (Completely disables SELinux; requires a full host reboot)"
    echo ""
    read -rp "Enter choice [1 or 2]: " CHOICE
    case "$CHOICE" in
        1|permissive) MODE="permissive" ;;
        2|disabled)   MODE="disabled" ;;
        *)
            echo "ERROR: Invalid choice. Exiting." >&2
            exit 1
            ;;
    esac
elif [[ "$MODE" != "permissive" && "$MODE" != "disabled" ]]; then
    echo "Usage: $0 [permissive|disabled]" >&2
    exit 1
fi

# Backup /etc/selinux/config
cp -p "$SELINUX_CONFIG" "${SELINUX_CONFIG}${BACKUP_SUFFIX}"
echo "[OK] Backed up $SELINUX_CONFIG to ${SELINUX_CONFIG}${BACKUP_SUFFIX}"

# Update SELINUX= line in /etc/selinux/config
if grep -qE "^[[:space:]]*SELINUX=" "$SELINUX_CONFIG"; then
    sed -i -E "s|^[[:space:]]*SELINUX=.*|SELINUX=${MODE}|" "$SELINUX_CONFIG"
else
    echo "SELINUX=${MODE}" >> "$SELINUX_CONFIG"
fi
echo "[OK] Set SELINUX=${MODE} in $SELINUX_CONFIG"

# Apply runtime changes and handle RHEL 9+ kernel boot parameter behavior
CURRENT_STATE=$(getenforce 2>/dev/null || echo "Disabled")

if [[ "$MODE" == "permissive" ]]; then
    if [[ "$CURRENT_STATE" == "Enforcing" ]]; then
        setenforce 0
        echo "[OK] Switched active SELinux runtime mode to Permissive immediately."
    elif [[ "$CURRENT_STATE" == "Disabled" ]]; then
        echo "[NOTE] SELinux is currently Disabled in the running kernel. A reboot is required to enter Permissive mode."
    else
        echo "[OK] SELinux is already running in Permissive mode."
    fi

elif [[ "$MODE" == "disabled" ]]; then
    # On RHEL 9+, disabling SELinux via /etc/selinux/config is deprecated;
    # grubby --args="selinux=0" is required to fully disable it in the kernel.
    if command -v grubby &>/dev/null; then
        grubby --update-kernel=ALL --args="selinux=0"
        echo "[OK] Added 'selinux=0' kernel boot argument via grubby (required on RHEL 9+ derivatives)."
    fi

    # Set runtime to permissive immediately so Splunk isn't blocked prior to reboot
    if [[ "$CURRENT_STATE" == "Enforcing" ]]; then
        setenforce 0
        echo "[OK] Switched active runtime mode to Permissive immediately."
    fi
    echo "[IMPORTANT] A full host reboot is required for SELinux 'disabled' mode to take effect."
fi

echo ""
echo "Verification:"
echo "  Config file setting : $(grep -E '^SELINUX=' "$SELINUX_CONFIG")"
echo "  Active runtime mode : $(getenforce 2>/dev/null || echo 'Unknown')"

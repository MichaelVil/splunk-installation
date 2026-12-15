#!/usr/bin/env bash
# Script: configure_splunk_sudo.sh
# Purpose: Safely grant sudo privileges to the 'splunk' user via /etc/sudoers.d/
#          with visudo syntax validation across RHEL and derivatives.

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "ERROR: This script must be run as root." >&2
    exit 1
fi

SPLUNK_USER="${SPLUNK_USER:-splunk}"
SUDOERS_DIR="/etc/sudoers.d"
SUDOERS_FILE="${SUDOERS_DIR}/${SPLUNK_USER}"
SUDO_RULE="${SPLUNK_USER} ALL=(ALL:ALL) ALL"

if ! id "$SPLUNK_USER" &>/dev/null; then
    echo "ERROR: User '${SPLUNK_USER}' does not exist. Create it first." >&2
    exit 1
fi

if ! command -v visudo &>/dev/null; then
    echo "ERROR: visudo not found. Install the 'sudo' package first." >&2
    exit 1
fi

mkdir -p "$SUDOERS_DIR"

# Stage rule in a temp file and validate with visudo before installing
TMP_FILE=$(mktemp)
trap 'rm -f "$TMP_FILE"' EXIT

cat <<EOF > "$TMP_FILE"
# Allow ${SPLUNK_USER} to run any commands anywhere
${SUDO_RULE}
EOF

chmod 0440 "$TMP_FILE"
visudo -cf "$TMP_FILE"

install -o root -g root -m 0440 "$TMP_FILE" "$SUDOERS_FILE"
echo "[OK] Installed validated sudoers drop-in at ${SUDOERS_FILE}:"
cat "$SUDOERS_FILE"

echo ""
echo "Verification (sudo -l -U ${SPLUNK_USER}):"
sudo -l -U "$SPLUNK_USER"

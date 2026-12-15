#!/usr/bin/env bash
# Script: create_splunk_user.sh
# Purpose: Idempotently create the 'splunk' group and user across RHEL and derivatives.

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "ERROR: This script must be run as root." >&2
    exit 1
fi

SPLUNK_USER="${SPLUNK_USER:-splunk}"
SPLUNK_GROUP="${SPLUNK_GROUP:-splunk}"
SPLUNK_HOME="${SPLUNK_HOME:-/opt/splunk}"
SPLUNK_SHELL="${SPLUNK_SHELL:-/bin/bash}"

# Optional fixed IDs for shared storage (leave empty to auto-assign system IDs)
SPLUNK_UID="${SPLUNK_UID:-}"
SPLUNK_GID="${SPLUNK_GID:-}"

# 1. Create group if missing
if getent group "$SPLUNK_GROUP" &>/dev/null; then
    echo "[OK] Group '${SPLUNK_GROUP}' already exists (GID: $(getent group "$SPLUNK_GROUP" | cut -d: -f3))."
else
    GROUP_ARGS=()
    if [[ -n "$SPLUNK_GID" ]]; then
        if getent group "$SPLUNK_GID" &>/dev/null; then
            echo "ERROR: GID '${SPLUNK_GID}' is already in use by another group." >&2
            exit 1
        fi
        GROUP_ARGS+=(-g "$SPLUNK_GID")
    else
        GROUP_ARGS+=(-r)
    fi

    groupadd "${GROUP_ARGS[@]}" "$SPLUNK_GROUP"
    echo "[OK] Created group '${SPLUNK_GROUP}' (GID: $(getent group "$SPLUNK_GROUP" | cut -d: -f3))."
fi

# 2. Create user if missing
if id "$SPLUNK_USER" &>/dev/null; then
    echo "[OK] User '${SPLUNK_USER}' already exists (UID: $(id -u "$SPLUNK_USER"))."
else
    USER_ARGS=(
        -g "$SPLUNK_GROUP"
        -d "$SPLUNK_HOME"
        -M
        -s "$SPLUNK_SHELL"
        -c "Splunk Server"
    )

    if [[ -n "$SPLUNK_UID" ]]; then
        if getent passwd "$SPLUNK_UID" &>/dev/null; then
            echo "ERROR: UID '${SPLUNK_UID}' is already in use by another user." >&2
            exit 1
        fi
        USER_ARGS+=(-u "$SPLUNK_UID")
    else
        USER_ARGS+=(-r)
    fi

    useradd "${USER_ARGS[@]}" "$SPLUNK_USER"
    echo "[OK] Created user '${SPLUNK_USER}' (UID: $(id -u "$SPLUNK_USER"), Home: ${SPLUNK_HOME})."
fi

# 3. Ensure home directory exists with splunk ownership
mkdir -p "$SPLUNK_HOME"
chown "${SPLUNK_USER}:${SPLUNK_GROUP}" "$SPLUNK_HOME"
echo "[OK] Verified directory '${SPLUNK_HOME}' is owned by ${SPLUNK_USER}:${SPLUNK_GROUP}."

echo ""
echo "Account summary:"
id "$SPLUNK_USER"

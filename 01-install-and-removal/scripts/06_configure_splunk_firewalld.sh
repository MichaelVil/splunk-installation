#!/usr/bin/env bash
# Script: configure_splunk_firewalld.sh
# Purpose: Open required Splunk ports in firewalld by Splunk architectural role
#          across RHEL and RHEL derivatives (Rocky, Alma, Oracle, CentOS, Amazon Linux).

set -euo pipefail

if [[ $EUID -ne 0 ]]; then
    echo "ERROR: This script must be run as root." >&2
    exit 1
fi

if ! command -v firewall-cmd &>/dev/null; then
    echo "ERROR: firewall-cmd not found. Is firewalld installed?" >&2
    exit 1
fi

if ! systemctl is-active --quiet firewalld; then
    echo "[WARN] firewalld is not currently running."
    read -rp "Do you want to enable and start firewalld now? [y/N]: " START_FW
    if [[ "$START_FW" =~ ^[Yy]$ ]]; then
        systemctl enable --now firewalld
        echo "[OK] firewalld enabled and started."
    else
        echo "Exiting without changes."
        exit 0
    fi
fi

# -----------------------------------------------------------------
# Port Definitions by Splunk Architectural Role
# -----------------------------------------------------------------
# 22/tcp   : SSH administrative access
# 8000/tcp : Splunk Web
# 8089/tcp : splunkd Management / REST / Deployment / Distributed Search
# 8088/tcp : HTTP Event Collector (HEC)
# 9997/tcp : Splunk-to-Splunk (S2S) data receiving
# 8191/tcp : KV Store (MongoDB)
# 9887/tcp : Indexer Cluster replication
# 8080/tcp : Indexer / SHC internal replication/appserver
# 8181/tcp : Search Head Cluster (SHC) replication

UF_PORTS=("22/tcp" "8089/tcp")
HF_PORTS=("22/tcp" "8000/tcp" "8089/tcp" "8088/tcp" "9997/tcp")
INDEXER_PORTS=("22/tcp" "8000/tcp" "8089/tcp" "8088/tcp" "9997/tcp" "9887/tcp" "8080/tcp")
SH_PORTS=("22/tcp" "8000/tcp" "8089/tcp" "8191/tcp")
SHC_PORTS=("22/tcp" "8000/tcp" "8089/tcp" "8191/tcp" "8181/tcp" "8080/tcp")
MGMT_PORTS=("22/tcp" "8000/tcp" "8089/tcp" "8191/tcp")
STANDALONE_PORTS=("22/tcp" "8000/tcp" "8089/tcp" "8088/tcp" "9997/tcp" "8191/tcp")

ROLE="${1:-}"
ROLE=$(echo "$ROLE" | tr '[:upper:]' '[:lower:]')

if [[ -z "$ROLE" ]]; then
    echo "Active firewalld zone(s): $(firewall-cmd --get-active-zones | head -n 1)"
    echo "Current open ports     : $(firewall-cmd --list-ports || echo 'None')"
    echo ""
    echo "Select the Splunk role for this host:"
    echo "  1) uf          - Universal Forwarder (22, 8089)"
    echo "  2) hf          - Heavy Forwarder (22, 8000, 8089, 8088, 9997)"
    echo "  3) indexer     - Indexer / Clustered Peer (22, 8000, 8089, 8088, 9997, 9887, 8080)"
    echo "  4) sh          - Standalone Search Head (22, 8000, 8089, 8191)"
    echo "  5) shc         - Search Head Cluster Member (22, 8000, 8089, 8191, 8181, 8080)"
    echo "  6) mgmt        - Cluster Manager / License Manager / Deployer / DS / MC (22, 8000, 8089, 8191)"
    echo "  7) standalone  - All-in-One Single Instance (22, 8000, 8089, 8088, 9997, 8191)"
    echo "  8) custom      - Enter custom comma-separated ports (e.g., 8089/tcp,514/udp)"
    echo ""
    read -rp "Enter choice [1-8]: " CHOICE
    case "$CHOICE" in
        1|uf)           ROLE="uf" ;;
        2|hf)           ROLE="hf" ;;
        3|indexer|idx)  ROLE="indexer" ;;
        4|sh)           ROLE="sh" ;;
        5|shc)          ROLE="shc" ;;
        6|mgmt|cm|lm)   ROLE="mgmt" ;;
        7|standalone)   ROLE="standalone" ;;
        8|custom)       ROLE="custom" ;;
        *)
            echo "ERROR: Invalid choice. Exiting." >&2
            exit 1
            ;;
    esac
fi

PORTS_TO_OPEN=()

case "$ROLE" in
    uf)
        PORTS_TO_OPEN=("${UF_PORTS[@]}")
        ;;
    hf)
        PORTS_TO_OPEN=("${HF_PORTS[@]}")
        ;;
    indexer|idx)
        PORTS_TO_OPEN=("${INDEXER_PORTS[@]}")
        ;;
    sh|searchhead)
        PORTS_TO_OPEN=("${SH_PORTS[@]}")
        ;;
    shc)
        PORTS_TO_OPEN=("${SHC_PORTS[@]}")
        ;;
    mgmt|cm|lm|deployer|ds|mc)
        PORTS_TO_OPEN=("${MGMT_PORTS[@]}")
        ;;
    standalone|allinone)
        PORTS_TO_OPEN=("${STANDALONE_PORTS[@]}")
        ;;
    custom)
        read -rp "Enter comma-separated ports with protocol (e.g., 8000/tcp,8089/tcp,22/tcp): " CUSTOM_INPUT
        IFS=',' read -ra PORTS_TO_OPEN <<< "$CUSTOM_INPUT"
        ;;
    *)
        if [[ "$ROLE" == *"/"* ]]; then
            IFS=',' read -ra PORTS_TO_OPEN <<< "$ROLE"
        else
            echo "Usage: $0 [uf|hf|indexer|sh|shc|mgmt|standalone|port1/tcp,port2/tcp]" >&2
            exit 1
        fi
        ;;
esac

echo ""
echo "[1/3] Current open ports before changes:"
firewall-cmd --list-ports

echo ""
echo "[2/3] Adding permanent firewalld rules for role '${ROLE}'..."
for port in "${PORTS_TO_OPEN[@]}"; do
    port=$(echo "$port" | xargs)
    [[ -z "$port" ]] && continue
    firewall-cmd --permanent --add-port="$port"
done

echo ""
echo "[3/3] Reloading firewalld..."
firewall-cmd --reload

echo ""
echo "================================================================="
echo " Verification - Active Permanent Ports:"
echo " $(firewall-cmd --list-ports)"
echo "================================================================="

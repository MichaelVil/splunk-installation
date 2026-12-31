#!/usr/bin/env bash
#
# splunk_downloader.sh
#
# Description:
#   Interactive CLI downloader for Splunk Enterprise and Splunk Universal
#   Forwarder (Windows x64 and Linux x64/amd64 only).
#
# Usage:
#   ./splunk_downloader.sh
# ------------------------------------------------------------------------------

set -o pipefail

SPLUNK_PAGES=(
  "https://www.splunk.com/en_us/download/universal-forwarder.html"
  "https://www.splunk.com/en_us/download/previous-releases-universal-forwarder.html"
  "https://www.splunk.com/en_us/download/splunk-enterprise.html"
  "https://www.splunk.com/en_us/download/previous-releases.html"
)

prompt_menu() {
  local title="$1"
  local zero_label="$2"
  shift 2
  local items=("$@")
  local count=${#items[@]}
  local i

  while true; do
    echo ""
    echo "$title"
    for ((i = 0; i < count; i++)); do
      printf "  %d) %s\n" "$((i + 1))" "${items[$i]}"
    done
    printf "  0) %s\n" "$zero_label"
    printf "Enter choice [0-%d]: " "$count"
    read -r MENU_CHOICE

    if [[ "$MENU_CHOICE" =~ ^[0-9]+$ ]] && (( MENU_CHOICE >= 0 && MENU_CHOICE <= count )); then
      return 0
    else
      echo "Invalid option. Please enter a number between 0 and $count."
    fi
  done
}

# Compare dotted versions: returns 0 if $1 >= $2, 1 otherwise (pure Bash)
ver_ge() {
  local IFS=.
  local i ver1=($1) ver2=($2)
  for ((i=${#ver1[@]}; i<${#ver2[@]}; i++)); do ver1[i]=0; done
  for ((i=0; i<${#ver1[@]}; i++)); do
    [[ -z ${ver2[i]} ]] && ver2[i]=0
    if ((10#${ver1[i]} > 10#${ver2[i]})); then return 0; fi
    if ((10#${ver1[i]} < 10#${ver2[i]})); then return 1; fi
  done
  return 0
}

echo "=========================================="
echo "   Splunk Interactive Downloader (x64)    "
echo "=========================================="

STEP=1

while true; do
  case "$STEP" in
    1)
      prompt_menu "Select Product:" "Exit" \
        "Splunk Enterprise" \
        "Splunk Universal Forwarder"

      case "$MENU_CHOICE" in
        1)
          PRODUCT="Splunk Enterprise"
          STEP=2
          ;;
        2)
          PRODUCT="Splunk Universal Forwarder"
          STEP=2
          ;;
        0)
          echo "Exiting."
          exit 0
          ;;
      esac
      ;;

    2)
      prompt_menu "Select Operating System ($PRODUCT):" "Back to previous menu" \
        "Linux" \
        "Windows"

      case "$MENU_CHOICE" in
        1)
          OS_CHOICE="Linux"
          STEP=3
          ;;
        2)
          OS_CHOICE="Windows"
          STEP=3
          ;;
        0)
          STEP=1
          ;;
      esac
      ;;

    3)
      if [[ "$OS_CHOICE" == "Windows" ]]; then
        FILE_OPTIONS=("msi")
      else
        FILE_OPTIONS=("rpm" "deb" "tgz")
      fi

      prompt_menu "Select File Type ($PRODUCT -> $OS_CHOICE x64):" "Back to previous menu" \
        "${FILE_OPTIONS[@]}"

      if [[ "$MENU_CHOICE" -eq 0 ]]; then
        STEP=2
      else
        EXT="${FILE_OPTIONS[$((MENU_CHOICE - 1))]}"
        STEP=4
      fi
      ;;

    4)
      echo ""
      echo "Fetching available $PRODUCT x64 packages for $OS_CHOICE (.$EXT)..."

      RAW_URLS=()
      while IFS= read -r url; do
        [[ -n "$url" ]] && RAW_URLS+=("$url")
      done < <(
        for page in "${SPLUNK_PAGES[@]}"; do
          curl -sL -A "Mozilla/5.0" "$page" 2>/dev/null \
            | grep -oE 'https://download\.splunk\.com/products/[^" <>]+' \
            | sed -E 's/\.sha512$//; s/\.md5$//'
        done | sort -u
      )

      if [[ ${#RAW_URLS[@]} -eq 0 ]]; then
        echo "ERROR: Could not retrieve any release URLs from splunk.com (check network/curl)."
        echo "Returning to previous menu..."
        STEP=3
        continue
      fi

      # Extract unique "version|hash" pairs (preferring x86_64/amd64/x64 hashes over ppc64le/arm/s390x)
      VER_HASHES=()
      while IFS= read -r vh; do
        [[ -n "$vh" ]] && VER_HASHES+=("$vh")
      done < <(
        printf "%s\n" "${RAW_URLS[@]}" \
          | grep -iE '(x86_64|amd64|x64)' \
          | sed -nE 's#.*/releases/([0-9]+\.[0-9.]+)/[^/]+/(splunkforwarder|splunk)-[0-9.]+-([0-9a-f]{12}).*#\1|\3#p' \
          | sort -t'|' -k1,1 -u \
          | awk -F'|' '{
              n = split($1, a, ".")
              printf "%04d.%04d.%04d.%04d|%s|%s\n", a[1]+0, a[2]+0, a[3]+0, a[4]+0, $1, $2
            }' \
          | sort -r \
          | cut -d'|' -f2,3
      )

      if [[ "$PRODUCT" == "Splunk Enterprise" ]]; then
        PDIR="splunk"
        PREFIX="splunk"
      else
        PDIR="universalforwarder"
        PREFIX="splunkforwarder"
      fi

      MATCHED_URLS=()
      for vh in "${VER_HASHES[@]}"; do
        VER="${vh%%|*}"
        HASH="${vh##*|}"
        BASE="https://download.splunk.com/products/${PDIR}/releases/${VER}"

        if [[ "$OS_CHOICE" == "Windows" && "$EXT" == "msi" ]]; then
          if ver_ge "$VER" "9.4.0"; then
            FNAME="${PREFIX}-${VER}-${HASH}-windows-x64.msi"
          else
            FNAME="${PREFIX}-${VER}-${HASH}-x64-release.msi"
          fi
          MATCHED_URLS+=("${BASE}/windows/${FNAME}")
        elif [[ "$OS_CHOICE" == "Linux" && "$EXT" == "rpm" ]]; then
          if ver_ge "$VER" "9.0.5"; then
            FNAME="${PREFIX}-${VER}-${HASH}.x86_64.rpm"
          else
            FNAME="${PREFIX}-${VER}-${HASH}-linux-2.6-x86_64.rpm"
          fi
          MATCHED_URLS+=("${BASE}/linux/${FNAME}")
        elif [[ "$OS_CHOICE" == "Linux" && "$EXT" == "deb" ]]; then
          if ver_ge "$VER" "9.4.0"; then
            FNAME="${PREFIX}-${VER}-${HASH}-linux-amd64.deb"
          else
            FNAME="${PREFIX}-${VER}-${HASH}-linux-2.6-amd64.deb"
          fi
          MATCHED_URLS+=("${BASE}/linux/${FNAME}")
        elif [[ "$OS_CHOICE" == "Linux" && "$EXT" == "tgz" ]]; then
          if ver_ge "$VER" "9.4.0"; then
            FNAME="${PREFIX}-${VER}-${HASH}-linux-amd64.tgz"
          else
            FNAME="${PREFIX}-${VER}-${HASH}-Linux-x86_64.tgz"
          fi
          MATCHED_URLS+=("${BASE}/linux/${FNAME}")
        fi
      done

      if [[ ${#MATCHED_URLS[@]} -eq 0 ]]; then
        echo "No matching x64 packages found for $PRODUCT ($OS_CHOICE / .$EXT)."
        echo "Returning to previous menu..."
        STEP=3
        continue
      fi

      FILENAMES=()
      for url in "${MATCHED_URLS[@]}"; do
        FILENAMES+=("$(basename "$url")")
      done

      prompt_menu "Select Package ($PRODUCT -> $OS_CHOICE x64 -> .$EXT):" "Back to previous menu" \
        "${FILENAMES[@]}"

      if [[ "$MENU_CHOICE" -eq 0 ]]; then
        STEP=3
      else
        IDX=$((MENU_CHOICE - 1))
        SELECTED_FILE="${FILENAMES[$IDX]}"
        SELECTED_URL="${MATCHED_URLS[$IDX]}"
        STEP=5
      fi
      ;;

    5)
      echo ""
      echo "Selected File: $SELECTED_FILE"
      echo "Direct Link  : $SELECTED_URL"

      prompt_menu "Choose Action:" "Back to previous menu" \
        "Download package now" \
        "Exit"

      case "$MENU_CHOICE" in
        1)
          echo ""
          echo "Downloading $SELECTED_FILE..."
          curl -fL --progress-bar -o "$SELECTED_FILE" "$SELECTED_URL" || {
            echo "ERROR: Download failed."
            exit 2
          }

          echo ""
          echo "Fetching SHA512 checksum..."
          if curl -fsL -o "${SELECTED_FILE}.sha512" "${SELECTED_URL}.sha512"; then
            if command -v sha512sum >/dev/null 2>&1; then
              sha512sum -c "${SELECTED_FILE}.sha512"
            elif command -v shasum >/dev/null 2>&1; then
              shasum -a 512 -c "${SELECTED_FILE}.sha512"
            else
              echo "WARN: Neither sha512sum nor shasum found; skipping verification."
            fi
          else
            echo "WARN: .sha512 checksum file not available for this build."
          fi

          echo ""
          echo "Done! Saved to: $(pwd)/$SELECTED_FILE"
          exit 0
          ;;
        2)
          echo "Exiting."
          exit 0
          ;;
        0)
          STEP=4
          ;;
      esac
      ;;
  esac
done

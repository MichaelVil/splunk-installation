# Splunk Interactive Downloader (`splunk_downloader.sh`)

A **100% standalone**, interactive Bash CLI tool for discovering, listing, and downloading **Splunk Enterprise** and **Splunk Universal Forwarder** installation packages (64-bit x86_64 / amd64 / x64) directly from `download.splunk.com`.

> **Note:** This script is completely standalone and does **not** utilize any external files—such as static version lists, CSV catalogs, or mapping files—that require ongoing maintenance. It dynamically parses Splunk's native download pages in real time whenever you run it.

---

## Features

* **Completely Standalone (No External Lists to Maintain):** Does not rely on external CSVs, text files, or community version lists. Every run parses Splunk's native public download pages directly and derives valid `download.splunk.com` package URLs automatically.
* **Interactive Vertical Menus:** Clean, single-column menu navigation with `0) Back to previous menu` (or `0) Exit` at the top level) on every screen.
* **64-Bit Focused:** Filters exclusively for **Windows x64** (`.msi`) and **Linux x64 / amd64** (`.rpm`, `.deb`, `.tgz`), automatically handling Splunk's version-based filename changes across `8.x`, `9.x`, and `10.x` releases.
* **Direct URL Preview & SHA512 Verification:** Prints the direct `download.splunk.com` link before downloading, pulls the matching `.sha512` checksum file, and verifies integrity automatically (`sha512sum` on Linux, `shasum -a 512` on macOS).

---

## Prerequisites

* **OS:** Linux (RHEL, Rocky, AlmaLinux, Ubuntu, Debian, etc.) or macOS
* **Shell & Utilities:** `bash` (3.2+), `curl`, `awk`, `sed`, `grep`, and `sha512sum` (or `shasum` on macOS)
* **Network:** Outbound HTTPS (`443`) access to `www.splunk.com` and `download.splunk.com`

---

## Quick Start

### 1. Download and Make Executable

```bash
chmod +x splunk_downloader.sh
```

*(If you saved the file as `splunk_downloader-v18.sh`, rename it with `mv splunk_downloader-v18.sh splunk_downloader.sh` first.)*

### 2. Run the Interactive Menu

```bash
./splunk_downloader.sh
```

---

## Menu Workflow

1. **Select Product:**
   * `1) Splunk Enterprise`
   * `2) Splunk Universal Forwarder`
   * `0) Exit`
2. **Select Operating System:**
   * `1) Linux`
   * `2) Windows`
   * `0) Back to previous menu`
3. **Select File Type:**
   * **Linux:** `1) rpm`, `2) deb`, `3) tgz`
   * **Windows:** `1) msi`
   * `0) Back to previous menu`
4. **Select Package:**
   * Displays all discovered releases sorted from newest to oldest in a vertical list (`0` returns to the file type menu).
5. **Choose Action:**
   * Prints the exact filename and direct `download.splunk.com` URL.
   * `1) Download package now` — Downloads the binary to your current working directory and verifies its `.sha512` hash.
   * `2) Exit`
   * `0) Back to previous menu`

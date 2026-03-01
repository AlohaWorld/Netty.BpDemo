#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
LIB_DIR="$ROOT_DIR/lib"

print_downloader_help() {
  echo "[ERROR] Neither curl nor wget was found."
  echo "[HINT] Install one of them, then re-run this script."
  echo "       curl download: https://curl.se/download.html"
  echo "       wget download: https://www.gnu.org/software/wget/"
  echo "       macOS(Homebrew): brew install curl  OR  brew install wget"
  echo "       Ubuntu/Debian:   sudo apt install curl  OR  sudo apt install wget"
}

pick_downloader() {
  if command -v curl >/dev/null 2>&1; then
    echo "curl"
    return 0
  fi
  if command -v wget >/dev/null 2>&1; then
    echo "wget"
    return 0
  fi
  return 1
}

download_file() {
  local downloader="$1"
  local url="$2"
  local target="$3"
  local tmp="${target}.part"

  if [[ "$downloader" == "curl" ]]; then
    curl -fL -o "$tmp" "$url"
  else
    wget -O "$tmp" "$url"
  fi
  mv "$tmp" "$target"
}

verify_size() {
  local file="$1"
  local expected="$2"
  local actual
  actual="$(wc -c < "$file" | tr -d ' ')"
  if [[ "$actual" != "$expected" ]]; then
    echo "[ERROR] Size check failed for $file"
    echo "        expected=$expected actual=$actual"
    exit 1
  fi
}

ensure_dep() {
  local downloader="$1"
  local name="$2"
  local expected_size="$3"
  local url="$4"
  local path="$LIB_DIR/$name"

  if [[ -f "$path" ]]; then
    local current_size
    current_size="$(wc -c < "$path" | tr -d ' ')"
    if [[ "$current_size" == "$expected_size" ]]; then
      echo "[OK] exists: $name (size=$current_size)"
      return 0
    fi
    echo "[WARN] size mismatch, re-downloading: $name (current=$current_size expected=$expected_size)"
  else
    echo "[INFO] downloading: $name"
  fi

  download_file "$downloader" "$url" "$path"
  verify_size "$path" "$expected_size"
  echo "[OK] downloaded: $name (size=$expected_size)"
}

mkdir -p "$LIB_DIR"

if ! DOWNLOADER="$(pick_downloader)"; then
  print_downloader_help
  exit 1
fi

echo "[INFO] using downloader: $DOWNLOADER"

ensure_dep "$DOWNLOADER" \
  "netty-common-4.1.100.Final.jar" \
  "660474" \
  "https://repo1.maven.org/maven2/io/netty/netty-common/4.1.100.Final/netty-common-4.1.100.Final.jar"
ensure_dep "$DOWNLOADER" \
  "netty-buffer-4.1.100.Final.jar" \
  "306739" \
  "https://repo1.maven.org/maven2/io/netty/netty-buffer/4.1.100.Final/netty-buffer-4.1.100.Final.jar"
ensure_dep "$DOWNLOADER" \
  "netty-transport-4.1.100.Final.jar" \
  "489999" \
  "https://repo1.maven.org/maven2/io/netty/netty-transport/4.1.100.Final/netty-transport-4.1.100.Final.jar"
ensure_dep "$DOWNLOADER" \
  "netty-resolver-4.1.100.Final.jar" \
  "37795" \
  "https://repo1.maven.org/maven2/io/netty/netty-resolver/4.1.100.Final/netty-resolver-4.1.100.Final.jar"

echo "[OK] all Netty dependencies are ready in: $LIB_DIR"

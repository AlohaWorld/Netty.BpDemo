#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
HOST="${1:-127.0.0.1}"
PORT="${2:-18080}"
MIN_JAVA_MAJOR=8

print_java_install_help() {
  echo "[HINT] Please install Azul Zulu JDK/JRE (recommended 17 LTS):"
  echo "       https://www.azul.com/downloads/?package=jdk"
  echo "       https://www.azul.com/downloads/?package=jre"
  echo "       Then reopen terminal and verify: java -version"
}

get_java_major() {
  local v
  v="$(java -version 2>&1 | awk -F '\"' '/version/ {print $2; exit}')"
  if [[ -z "$v" ]]; then
    return 1
  fi
  if [[ "$v" == 1.* ]]; then
    echo "${v#1.}" | awk -F '.' '{print $1}'
  else
    echo "$v" | awk -F '.' '{print $1}'
  fi
}

check_java_runtime() {
  if ! command -v java >/dev/null 2>&1; then
    echo "[ERROR] Missing command: java"
    print_java_install_help
    exit 1
  fi

  local major
  if ! major="$(get_java_major)"; then
    echo "[ERROR] Unable to parse Java version from 'java -version'."
    print_java_install_help
    exit 1
  fi
  if ! [[ "$major" =~ ^[0-9]+$ ]]; then
    echo "[ERROR] Unrecognized Java major version: $major"
    print_java_install_help
    exit 1
  fi
  if (( major < MIN_JAVA_MAJOR )); then
    echo "[ERROR] Java $major is too old. Need Java $MIN_JAVA_MAJOR+."
    print_java_install_help
    exit 1
  fi
}

check_java_runtime

if [[ ! -f "$ROOT_DIR/bin/BpDemoClient.jar" ]]; then
  echo "[ERROR] Missing executable jar: $ROOT_DIR/bin/BpDemoClient.jar"
  echo "[HINT] Run: bash \"$ROOT_DIR/1-compile.sh\""
  exit 1
fi

java -jar "$ROOT_DIR/bin/BpDemoClient.jar" "$HOST" "$PORT"

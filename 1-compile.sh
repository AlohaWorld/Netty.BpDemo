#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BIN_DIR="$ROOT_DIR/bin"
BUILD_DIR="$BIN_DIR/build"
MIN_JAVA_MAJOR=8

print_java_install_help() {
  echo "[HINT] Please install Azul Zulu JDK (recommended 17 LTS):"
  echo "       https://www.azul.com/downloads/?package=jdk"
  echo "       JRE download page: https://www.azul.com/downloads/?package=jre"
  echo "       Then reopen terminal and verify:"
  echo "         java -version"
  echo "         javac -version"
  echo "         jar --version"
}

require_cmd() {
  local cmd="$1"
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "[ERROR] Missing command: $cmd"
    print_java_install_help
    exit 1
  fi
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

check_java() {
  require_cmd java
  require_cmd javac
  require_cmd jar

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

check_dep_file() {
  local file="$1"
  local expected_size="$2"
  local path="$ROOT_DIR/lib/$file"
  if [[ ! -f "$path" ]]; then
    echo "[ERROR] Missing dependency: $path"
    echo "[HINT] Run: bash \"$ROOT_DIR/0-setup-deps.sh\""
    exit 1
  fi
  local actual_size
  actual_size="$(wc -c < "$path" | tr -d ' ')"
  if [[ "$actual_size" != "$expected_size" ]]; then
    echo "[ERROR] Dependency size mismatch: $path"
    echo "        expected=$expected_size actual=$actual_size"
    echo "[HINT] Run: bash \"$ROOT_DIR/0-setup-deps.sh\""
    exit 1
  fi
}

check_dependencies() {
  check_dep_file "netty-common-4.1.100.Final.jar" "660474"
  check_dep_file "netty-buffer-4.1.100.Final.jar" "306739"
  check_dep_file "netty-transport-4.1.100.Final.jar" "489999"
  check_dep_file "netty-resolver-4.1.100.Final.jar" "37795"
}

check_java
check_dependencies

mkdir -p "$BIN_DIR" "$BUILD_DIR"

rm -f "$BIN_DIR/BpDemoServer.jar" "$BIN_DIR/BpDemoClient.jar"
rm -f "$BUILD_DIR"/BpDemo*.class "$BUILD_DIR"/MANIFEST_*.MF

javac -encoding UTF-8 -cp "$ROOT_DIR/lib/*" -d "$BUILD_DIR" \
  "$ROOT_DIR/BpDemoServer.java" "$ROOT_DIR/BpDemoClient.java"

cat > "$BUILD_DIR/MANIFEST_SERVER.MF" <<'EOF'
Manifest-Version: 1.0
Main-Class: BpDemoServer
Class-Path: ../lib/netty-common-4.1.100.Final.jar ../lib/netty-buffer-4.1.100.Final.jar ../lib/netty-transport-4.1.100.Final.jar ../lib/netty-resolver-4.1.100.Final.jar

EOF

cat > "$BUILD_DIR/MANIFEST_CLIENT.MF" <<'EOF'
Manifest-Version: 1.0
Main-Class: BpDemoClient
Class-Path: ../lib/netty-common-4.1.100.Final.jar ../lib/netty-buffer-4.1.100.Final.jar ../lib/netty-transport-4.1.100.Final.jar ../lib/netty-resolver-4.1.100.Final.jar

EOF

(
  cd "$BUILD_DIR"
  jar cfm "$BIN_DIR/BpDemoServer.jar" "$BUILD_DIR/MANIFEST_SERVER.MF" BpDemoServer*.class
  jar cfm "$BIN_DIR/BpDemoClient.jar" "$BUILD_DIR/MANIFEST_CLIENT.MF" BpDemoClient*.class
)

echo "[OK] built jars:"
echo "  $BIN_DIR/BpDemoServer.jar"
echo "  $BIN_DIR/BpDemoClient.jar"

#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: ./scripts/build_and_run.sh [run|--panel|--panel-preview|--panel-preview-light|--storage|--debug|--logs|--telemetry|--verify] [--appstore|--direct] [--configuration Debug|Release]

Examples:
  ./scripts/build_and_run.sh
  ./scripts/build_and_run.sh --verify
  ./scripts/build_and_run.sh --direct --storage
  ./scripts/build_and_run.sh --direct --logs
  ./scripts/build_and_run.sh --configuration Release --appstore
USAGE
}

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT="$ROOT_DIR/vitals.xcodeproj"
APP_NAME="Vitals"
BUNDLE_ID="com.vitals"
SCHEME="Vitals"
CONFIGURATION="Debug"
MODE="run"
BUILD_ROOT="$ROOT_DIR/build/local"
DERIVED_DATA="$BUILD_ROOT/DerivedData"
PRODUCTS_DIR="$BUILD_ROOT/Products/$CONFIGURATION"
APP_BUNDLE="$PRODUCTS_DIR/$APP_NAME.app"
APP_BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"

while [[ $# -gt 0 ]]; do
  case "$1" in
    run|--panel|panel|--panel-preview|--panel-preview-light|--storage|storage|--debug|debug|--logs|logs|--telemetry|telemetry|--verify|verify)
      MODE="$1"
      ;;
    --appstore|appstore|sandbox)
      SCHEME="Vitals"
      BUNDLE_ID="com.vitals"
      ;;
    --direct|direct)
      SCHEME="VitalsDirect"
      BUNDLE_ID="com.vitals.direct"
      ;;
    --configuration)
      shift
      CONFIGURATION="${1:-}"
      if [[ "$CONFIGURATION" != "Debug" && "$CONFIGURATION" != "Release" ]]; then
        echo "Invalid configuration: ${CONFIGURATION:-<empty>}" >&2
        usage
        exit 2
      fi
      PRODUCTS_DIR="$BUILD_ROOT/Products/$CONFIGURATION"
      APP_BUNDLE="$PRODUCTS_DIR/$APP_NAME.app"
      APP_BINARY="$APP_BUNDLE/Contents/MacOS/$APP_NAME"
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      exit 2
      ;;
  esac
  shift
done

stop_running_app() {
  pkill -x "$APP_NAME" >/dev/null 2>&1 || true
}

build_app() {
  mkdir -p "$PRODUCTS_DIR"
  xcodebuild \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration "$CONFIGURATION" \
    -destination 'platform=macOS' \
    -derivedDataPath "$DERIVED_DATA" \
    CONFIGURATION_BUILD_DIR="$PRODUCTS_DIR" \
    CODE_SIGNING_ALLOWED=NO \
    build
}

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

stop_running_app
build_app

case "$MODE" in
  run)
    open_app
    ;;
  --panel-preview)
    /usr/bin/open -n "$APP_BUNDLE" --args --panel-preview
    ;;
  --panel-preview-light)
    /usr/bin/open -n "$APP_BUNDLE" --args --panel-preview --panel-preview-light
    ;;
  --panel|panel)
    /usr/bin/open -n "$APP_BUNDLE" --args --monitor-panel
    ;;
  --storage|storage)
    /usr/bin/open -n "$APP_BUNDLE" --args --storage-analysis
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem BEGINSWITH \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 2
    pgrep -x "$APP_NAME" >/dev/null
    echo "$APP_NAME is running from $APP_BUNDLE"
    ;;
  *)
    echo "Unknown mode: $MODE" >&2
    usage
    exit 2
    ;;
esac

#!/usr/bin/env bash
# Authenticator macOS Build Script

set -euo pipefail

echo "==================================="
echo "  Authenticator Build Automation"
echo "==================================="

# Default variables
SCHEME="Authenticator"
PROJECT="Authenticator.xcodeproj"
CONFIG="Release"
DESTINATION="platform=macOS"

# Argument parsing
while [[ $# -gt 0 ]]; do
    case $1 in
        -d|--debug)
            CONFIG="Debug"
            shift
            ;;
        -r|--release)
            CONFIG="Release"
            shift
            ;;
        *)
            echo "[ERROR] Unknown option: $1"
            echo "Usage: ./build.sh [-d|--debug] [-r|--release]"
            exit 1
            ;;
    esac
done

echo "[SYSTEM] Resolving SPM Dependencies..."
xcodebuild -resolvePackageDependencies -project "$PROJECT"

echo "[SYSTEM] Executing $CONFIG build for macOS..."
xcodebuild build \
    -project "$PROJECT" \
    -scheme "$SCHEME" \
    -configuration "$CONFIG" \
    -destination "$DESTINATION"

echo "==================================="
echo "  [SUCCESS] BUILD SUCCEEDED"
echo "==================================="
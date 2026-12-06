#!/usr/bin/env bash
# Authenticator Install Script

set -euo pipefail

APP_NAME="Authenticator"
CONFIG="Release"

# Argument parsing (mirror build.sh)
while [[ $# -gt 0 ]]; do
    case "$1" in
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
            echo "Usage: ./install.sh [-d|--debug] [-r|--release]"
            exit 1
            ;;
    esac
done

echo "Installing $APP_NAME ($CONFIG) to /Applications..."

# Resolve the built app: prefer local ./build output, then DerivedData.
SOURCE_APP=""

if [[ -d "./build/$CONFIG/$APP_NAME.app" ]]; then
    SOURCE_APP="./build/$CONFIG/$APP_NAME.app"
else
    # Glob expands unquoted; $HOME expands where a literal tilde would not.
    for candidate in "$HOME"/Library/Developer/Xcode/DerivedData/Authenticator-*/Build/Products/"$CONFIG"/"$APP_NAME".app; do
        if [[ -d "$candidate" ]]; then
            SOURCE_APP="$candidate"
            break
        fi
    done
fi

if [[ -z "$SOURCE_APP" ]]; then
    echo "[ERROR] No built $APP_NAME.app found for configuration '$CONFIG'."
    echo "Build first: ./build.sh$([[ "$CONFIG" == "Debug" ]] && echo ' --debug')"
    exit 1
fi

echo "Found: $SOURCE_APP"

# Remove any existing install so cp does not nest inside it, then copy.
rm -rf "/Applications/$APP_NAME.app"
cp -R "$SOURCE_APP" /Applications/

echo "Installed to /Applications/$APP_NAME.app"

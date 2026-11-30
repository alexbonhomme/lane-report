#!/bin/sh
# Compiles Helper/main.swift into a bare binary inside the app bundle's
# Resources. At runtime the app copies it to
# ~/Library/Application Support/LaneReport/ and execs it from there —
# it MUST run outside the .app to dodge the bundled-app menu-bar gate.
set -e
OUT="$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/lane-menubar"
/usr/bin/swiftc -O "$SRCROOT/Helper/main.swift" -o "$OUT"

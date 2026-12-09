#!/bin/zsh
set -eu

root=${0:A:h:h}
check=false
if (( $# > 0 )); then
    if [[ $# != 1 || $1 != --check ]]; then
        print -u2 'Usage: ./scripts/build.sh [--check]'
        exit 2
    fi
    check=true
fi

output="$root/outputs"
app="$output/CustomDock.app"
if pids=$(/usr/bin/pgrep -xu "$EUID" CustomDock 2>/dev/null); then
    for pid in ${(f)pids}; do
        if [[ $(/bin/ps -ww -p "$pid" -o comm=) == "$app/Contents/MacOS/CustomDock" ]]; then
            print -u2 'Stop CustomDock before rebuilding with ./customdock stop.'
            exit 1
        fi
    done
fi

mkdir -p "$output"
stage=$(mktemp -d "$output/.build.XXXXXXXX")
trap 'rm -rf -- "$stage"' EXIT

if [[ $check == true ]]; then
    xcrun swiftc -module-cache-path "$stage/module-cache" -o "$stage/checks" \
        "$root/Sources/UI/DockGeometry.swift" "$root/Checks/GeometryChecks.swift"
    "$stage/checks"
    print 'Geometry, badge, hover, reveal delay, and animation checks passed.'
fi

built="$stage/CustomDock.app"
mkdir -p "$built/Contents/MacOS" "$built/Contents/Resources"
cp "$root/Resources/Info.plist" "$built/Contents/Info.plist"
plutil -lint "$built/Contents/Info.plist"
for localization in "$root"/Resources/*.lproj; do
    plutil -lint "$localization"/*.strings
    cp -R "$localization" "$built/Contents/Resources/"
done

xcrun --sdk macosx swiftc -target arm64-apple-macosx26.0 -O \
    -module-cache-path "$stage/module-cache" -o "$built/Contents/MacOS/CustomDock" \
    "$root"/Sources/App/*.swift "$root"/Sources/UI/*.swift "$root"/Sources/System/*.swift
/usr/bin/codesign --force --sign - "$built"
/usr/bin/codesign --verify --strict "$built"

if [[ -d "$app" ]]; then
    mv "$app" "$stage/previous.app"
fi
if ! mv "$built" "$app"; then
    if [[ -d "$stage/previous.app" ]]; then
        mv "$stage/previous.app" "$app"
    fi
    exit 1
fi
print -r -- "$app"

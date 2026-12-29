#!/bin/sh
# Copies the app and puts the game files it needs inside: package.sh <game folder> <app> <new app>
set -e
game=$1 app=$2 new=$3
find_ci() { find "$1" -mindepth 1 -maxdepth 1 -iname "$2" 2>/dev/null | head -1; }
assets=$(find_ci "$game" Assets); movies=$(find_ci "$game" Movies)
inst=$(find_ci "$game" 95instal)
[ -n "$inst" ] || { inst=$(find_ci "$game" Install); [ -z "$inst" ] || inst=$(find_ci "$inst" 3rdadv); }
fonts=$(find_ci "$inst" Fonts); exe=$(find_ci "$inst" 3rdadv32.exe)
for f in "$assets" "$movies" "$fonts" "$exe"; do
    [ -n "$f" ] || { echo "the game folder '$game' lacks Assets, Movies, Fonts or 3rdadv32.exe" >&2; exit 1; }
done
rm -rf "$new"; mkdir -p "$(dirname "$new")"
ditto "$app" "$new"
g="$new/Contents/Resources/Game"; mkdir -p "$g/95instal"
ditto --norsrc --noextattr "$assets" "$g/Assets"
ditto --norsrc --noextattr "$movies" "$g/Movies"
ditto --norsrc --noextattr "$fonts" "$g/95instal/Fonts"
cp -X "$exe" "$g/95instal/3rdadv32.exe"
find "$g" -name .DS_Store -delete
chmod -R u+w "$g"; xattr -cr "$new"
codesign --force --sign - "$new"
codesign --verify --strict "$new"
echo "made $new"

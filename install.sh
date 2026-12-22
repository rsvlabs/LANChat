#!/bin/sh
# Installs or upgrades LANChat in /Applications. Chat history is not touched.
#
#   sh install.sh            build this copy of the source and install it
#   sh install.sh --update   first get the latest source with git pull
#   sh install.sh --no-open  do not start the app afterwards
#
# Set INSTALL_DIR to install somewhere else, such as "$HOME/Applications".
set -e
cd "$(dirname "$0")"

update=no
launch=yes
for arg in "$@"; do
    case "$arg" in
        --update) update=yes ;;
        --no-open) launch=no ;;
        *) echo "Usage: sh install.sh [--update] [--no-open]" >&2; exit 1 ;;
    esac
done

if [ "$update" = yes ]; then
    git pull --ff-only
    # Start over, so that the script just pulled is the one that runs.
    if [ "$launch" = no ]; then exec sh ./install.sh --no-open; fi
    exec sh ./install.sh
fi

dir="${INSTALL_DIR:-/Applications}"
dest="$dir/LANChat.app"
mkdir -p "$dir"
if [ ! -w "$dir" ]; then
    echo "Cannot write to $dir. Try: INSTALL_DIR=\"\$HOME/Applications\" sh install.sh" >&2
    exit 1
fi

# Build first: if this fails, the installed app is left as it was.
sh build.sh

# Quit the installed copy, and any copy started from this folder.
running() {
    pgrep -f "^$dest/Contents/MacOS/LANChat" || pgrep -f "^$PWD/build/LANChat.app/Contents/MacOS/LANChat"
}
for pid in $(running); do kill "$pid" 2>/dev/null || true; done
tries=0
while running >/dev/null; do
    tries=$((tries + 1))
    if [ "$tries" -gt 50 ]; then echo "LANChat did not quit. Quit it and run this again." >&2; exit 1; fi
    sleep 0.1
done

# Copy next to the old app before replacing it, so a failed copy does no harm.
rm -rf "$dest.new"
ditto build/LANChat.app "$dest.new"
rm -rf "$dest"
mv "$dest.new" "$dest"
# Leave only one LANChat.app for Spotlight to find.
rm -rf build/LANChat.app

echo "Installed $dest"
if [ "$launch" = yes ]; then open "$dest"; fi

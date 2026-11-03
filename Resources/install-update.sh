#!/bin/sh
# Runs outside the application bundle so the bundle can be replaced safely.
set -eu
pid=$1
staged=$2
app=$3
version=$4
cache=$5
backup="${app}.previous"
incoming="${app}.incoming"
log="$cache/update-install.log"
mkdir -p "$cache"
exec >>"$log" 2>&1
case "$app" in /Applications/OpenWall.app|"$HOME/Applications/OpenWall.app") ;; *) exit 10;; esac
case "$staged" in "$cache/Updates/OpenWall.app") ;; *) exit 11;; esac
case "$version" in *[!0-9.]*|'') exit 12;; esac
# Only our own package paths are replaced. Never traverse the user's library.
count=0
while kill -0 "$pid" 2>/dev/null; do
  count=$((count + 1)); [ "$count" -lt 90 ] || exit 13
  sleep 1
done
[ ! -e "$backup" ] && [ ! -e "$incoming" ] || exit 14
rollback() {
  if [ -d "$backup" ]; then
    [ ! -d "$app" ] || /bin/rm -rf "$app"
    /bin/mv "$backup" "$app"
    /usr/bin/open -a "$app" || true
  fi
  [ ! -d "$incoming" ] || /bin/rm -rf "$incoming"
}
trap rollback EXIT HUP INT TERM
/usr/bin/ditto --norsrc "$staged" "$incoming"
/usr/bin/codesign --verify --deep --strict "$incoming"
/bin/mv "$app" "$backup"
/bin/mv "$incoming" "$app"
/usr/bin/open -n -a "$app"
count=0
until [ "$(cat "$cache/launched-version.txt" 2>/dev/null || true)" = "$version" ]; do
  count=$((count + 1)); [ "$count" -lt 45 ] || exit 15
  sleep 1
done
trap - EXIT HUP INT TERM
/bin/rm -rf "$backup" "$cache/Updates"
printf 'Installed OpenWall %s successfully.\n' "$version"

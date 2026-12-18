#!/usr/bin/env bash
# Install Splitwire as an Omarchy shell plugin.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TARGET="${XDG_CONFIG_HOME:-$HOME/.config}/omarchy/plugins/rezydev.splitwire"

if ! command -v python3 >/dev/null 2>&1; then
  echo "python3 is required by the Splitwire helper." >&2
  exit 1
fi

if ! command -v omarchy >/dev/null 2>&1; then
  echo "omarchy was not found; this plugin is meant for an Omarchy desktop." >&2
  exit 1
fi

chmod +x "$HERE/bin/splitwire"
mkdir -p "$(dirname "$TARGET")"

# An older development install may have been a symlink; replace it with a real
# folder so the copy below is the only thing the shell sees.
if [ -L "$TARGET" ]; then
  rm -f "$TARGET"
fi

if command -v rsync >/dev/null 2>&1; then
  # Sync in place. Removing the plugin folder out from under a running shell
  # makes it lose the widget until a restart; rsync keeps the directory alive.
  mkdir -p "$TARGET"
  rsync -a --delete --delete-excluded \
    --exclude '.git' --exclude 'tests' --exclude 'docs' --exclude '__pycache__' --exclude '*.pyc' \
    --exclude 'install.sh' --exclude 'update.sh' \
    "$HERE/" "$TARGET/"
else
  rm -rf "$TARGET"
  mkdir -p "$TARGET"
  cp -r "$HERE/." "$TARGET/"
  rm -rf "$TARGET/.git" "$TARGET/tests" "$TARGET/docs" "$TARGET/__pycache__" "$TARGET/install.sh" "$TARGET/update.sh"
fi

chmod +x "$TARGET/bin/splitwire"

omarchy plugin validate "$TARGET"
omarchy plugin enable rezydev.splitwire --section right 2>/dev/null \
  || omarchy bar put rezydev.splitwire right \
  || true

cat <<'EOF'
Splitwire installed.

Click the ethernet glyph in the bar. If it is not there yet, reload the shell:
  omarchy-shell shell reloadPlugins
EOF

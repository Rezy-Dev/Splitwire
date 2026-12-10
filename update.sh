#!/usr/bin/env bash
# Pull the latest Splitwire and reinstall it over the current plugin.
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$HERE"

PULL=1
for arg in "$@"; do
  case "$arg" in
    --no-pull) PULL=0 ;;
    -h|--help)
      cat <<'EOF'
Usage: ./update.sh [--no-pull]

  --no-pull   reinstall the current checkout without touching git
EOF
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 2
      ;;
  esac
done

if [ "$PULL" -eq 1 ]; then
  if [ -d .git ]; then
    if git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
      echo "Pulling the latest Splitwire…"
      git -c pull.rebase=false pull --ff-only
    else
      echo "No upstream branch configured; using the current checkout."
    fi
  else
    echo "Not a git checkout; reinstalling the files as they are."
  fi
fi

"$HERE/install.sh"

VERSION="$(python3 -c 'import json,sys; print(json.load(open(sys.argv[1]))["version"])' "$HERE/manifest.json")"
printf '\nSplitwire %s is installed.\n' "$VERSION"
cat <<'EOF'
If the panel still runs the old build, reload the shell:
  omarchy-shell shell reloadPlugins
EOF

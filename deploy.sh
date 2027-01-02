#!/bin/sh
# Updates the Pi's Flipper: pull, build, migrate, restart.
set -eu

# A function, so a pull can't change the script while it runs.
deploy() {
  cd -P -- "$(dirname -- "$0")"

  if [ "$(id -u)" = 0 ]; then
    echo "Run as the Pi's own user, not root." >&2
    exit 1
  fi

  if [ ! -f .env ]; then
    echo "No .env file. See server/README.md." >&2
    exit 1
  fi

  changes=$(git status --porcelain -- server/priv/repo/seeds)
  if [ -n "$changes" ]; then
    echo "The seed files have uncommitted changes. Commit and push them first:" >&2
    echo "$changes" >&2
    exit 1
  fi

  # The rest runs from the pulled script, so this deploy gets its changes.
  if [ "${1:-}" != --pulled ]; then
    git pull --ff-only
    exec ./deploy.sh --pulled
  fi

  # Docker would create a missing folder as root, which Flipper can't write.
  mkdir -p "$HOME/flipper-data/photos" "$HOME/flipper-data/nifty" \
    "$HOME/flipper-data/logs"

  PUID=$(id -u)
  PGID=$(id -g)
  export PUID PGID

  docker compose build
  docker compose run --rm flipper /app/bin/migrate
  docker compose run --rm flipper /app/bin/seed
  docker compose up -d
}

deploy "$@"

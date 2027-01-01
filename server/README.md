# Flipper server

## Setup

1. Run PostgreSQL on `localhost` with user and password `postgres`.
2. In the repo root, `cp mise.local.toml.example mise.local.toml`, fill it in, and run `mise trust`. Every worktree needs its own copy.
3. Install CPU PyTorch and `transformers` for the local `python3`.
4. Install `inotify-tools` for live reload.
5. Run `mix setup`.

## Run

`mix phx.server`, then open `http://<laptop>:4000` from any machine on the LAN.

## Production

`docker build -t flipper .` builds a release. Run it with `-v flipper-data:/data` and an env file, behind a TLS proxy that sets `X-Forwarded-Proto`.

Required:

- `DATABASE_URL`: `ecto://USER:PASS@HOST/DATABASE`
- `SECRET_KEY_BASE`: a new one from `mix phx.gen.secret`
- `PHX_HOST`
- `PUSHOVER_TOKEN`, `PUSHOVER_USER`, `ANTHROPIC_API_KEY`

Optional:

- `EXTENSION_TOKEN`, `PORT` (4000), `POOL_SIZE` (10)
- `PHOTO_DIR`, `SEEDS_DIR`, `EBAY_COOKIE_PATH`: under `/data` in the image
- `IMPORT_DRAFTS`: `false` in the image, which has no Python for photo edits

Before the first start, run `/app/bin/migrate` and `/app/bin/seed` in the container.

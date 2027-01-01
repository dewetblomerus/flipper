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

The image builds a release. `.env.example` lists the required variables.

Optional:

- `PORT` (4000), `POOL_SIZE` (10)
- `PHOTO_DIR`, `SEEDS_DIR`, `EBAY_COOKIE_PATH`: under `/data` in the image
- `IMPORT_DRAFTS`: `false` in the image, which has no Python for photo edits

## Raspberry Pi

`compose.yaml` runs the release and PostgreSQL. It needs a 64-bit OS (`uname -m` prints `aarch64`), Git, and Docker with Compose.

### Set up

1. Let your user run Docker: `sudo usermod -aG docker $USER`, then log in again.
2. Start Docker at boot: `sudo systemctl enable docker`.
3. Add a deploy key with write access to the GitHub repo, then clone over SSH.
4. `cp .env.example .env`, `chmod 600 .env`, and fill it in.
5. Run `./deploy.sh`.

Open `http://<PHX_HOST>:4000`. Live pages work only at that host.

### Update

`./deploy.sh` pulls, builds, migrates, and restarts. It stops while the seed files have uncommitted changes.

### Prompts and descriptions

Saves rewrite `server/priv/repo/seeds/`. Commit and push from the Pi, and pull on the laptop often. Edit them on the Pi: seed files fill empty tables only.

### Data

- Photos: `~/flipper-data/photos`
- eBay cookie: `~/flipper-data/ebay`
- Database: the `flipper_postgres` volume

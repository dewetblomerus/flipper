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

`compose.yaml` runs the release, PostgreSQL, and Caddy for HTTPS. It needs a 64-bit OS (`uname -m` prints `aarch64`), Git, and Docker with Compose.

### Set up

1. Let your user run Docker: `sudo usermod -aG docker $USER`, then log in again.
2. Start Docker at boot: `sudo systemctl enable docker`.
3. Add a deploy key with write access to the GitHub repo, then clone over SSH.
4. Set up [HTTPS](#https).
5. `cp .env.example .env`, `chmod 600 .env`, and fill it in.
6. Run `./deploy.sh`.

Open `https://<PHX_HOST>`. Live pages work only at that host.

### HTTPS

Flipper answers only inside the house, with a Let's Encrypt certificate. It needs a domain with DNS on Cloudflare; below, `flipper.example.com`.

1. Give the Pi a fixed IP on the router.
2. Add a DNS-only (unproxied) `A` record for `flipper.example.com` pointing at that IP.
3. Check that ports 80 and 443 are free: `sudo ss -ltnp | grep -E ':(80|443) '` prints nothing.
4. Create a Cloudflare API token limited to that domain, with Zone Read and DNS Edit. It can edit every record, so keep it only in the Pi's `.env`.
5. In `.env`, set `PHX_HOST=flipper.example.com` and `CF_API_TOKEN`.

Add no port forward on the router. `docker compose logs -f caddy` shows the certificate being obtained; Caddy renews it.

If `dig +short flipper.example.com` prints nothing but adding `@1.1.1.1` works, the router drops answers with local IPs. Allow the domain there, or add the record as local DNS.

### Update

`./deploy.sh` pulls, builds, migrates, and restarts. It stops while the seed files have uncommitted changes.

### Prompts and descriptions

Saves rewrite `server/priv/repo/seeds/`. Commit and push from the Pi, and pull on the laptop often. Edit them on the Pi: seed files fill empty tables only.

### Data

- Photos: `~/flipper-data/photos`
- eBay cookie: `~/flipper-data/ebay`
- Database: the `flipper_postgres` volume

# Flipper server

## Setup

1. Run PostgreSQL on `localhost` with user and password `postgres`.
2. In the repo root, `cp mise.local.toml.example mise.local.toml`, fill it in, and run `mise trust`. Every worktree needs its own copy.
3. Install CPU PyTorch and `transformers` for the local `python3`.
4. Install `inotify-tools` for live reload.
5. Run `mix setup`.

## Run

`mix phx.server`, then open `http://<laptop>:4000` from any machine on the LAN.

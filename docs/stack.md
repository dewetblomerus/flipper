# Stack

- Elixir / Phoenix LiveView
- PostgreSQL
- Oban (open-source) for background jobs, with Oban Web at `/oban`
- In dev, the server also logs to `server/log/dev.log`, with timestamps
- [Grounding DINO base](https://huggingface.co/IDEA-Research/grounding-dino-base) finds the product box from the draft title. Pillow crops and brightens the original photo. The local `python3` needs CPU PyTorch and `transformers`.
- Anthropic Messages API, called with Req, chooses the canned description. The server does not start without `ANTHROPIC_API_KEY`.
- Fly.io — a small shared-cpu machine is sufficient

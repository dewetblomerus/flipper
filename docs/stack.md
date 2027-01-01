# Stack

- Elixir / Phoenix LiveView
- PostgreSQL
- Oban (open-source) for background jobs, with Oban Web at `/oban`
- The server also logs to `server/log/dev.log`, with timestamps
- [Grounding DINO base](https://huggingface.co/IDEA-Research/grounding-dino-base) finds the product box from the draft title. Pillow crops and brightens the original photo. The local `python3` needs CPU PyTorch and `transformers`.
- Anthropic Messages API, called with Req, chooses and personalizes the canned description, reads sticky notes, and titles phone drafts. The server does not start without `ANTHROPIC_API_KEY`.
- [libvips](https://www.libvips.org), through Vix, shrinks photos too large for the API.
- Pushover sends the cookie alert. A Chrome [extension](../extension/README.md) saves the eBay cookie.
- Runs with `mix phx.server` on one laptop and serves the LAN.
- Builds as a Docker [release](../server/README.md#production).

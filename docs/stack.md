# Stack

- Elixir / Phoenix LiveView
- PostgreSQL
- Oban (open-source) for background jobs, with Oban Web at `/oban`
- The server also logs to `server/log/dev.log`, with timestamps
- Prod serves its [logs](logs.md) at `/logs`
- Anthropic Messages API, called with Req, chooses and personalizes the canned description, reads sticky notes, and titles drafts. The server does not start without `ANTHROPIC_API_KEY`.
- [libvips](https://www.libvips.org), through Vix, shrinks photos too large for the API.
- [Nifty](nifty.md)'s MCP server, called with Req.
- Pushover sends the Nifty reconnect alert.
- Runs with `mix phx.server` on one laptop and serves the LAN.
- Builds as a Docker [release](../server/README.md#production).

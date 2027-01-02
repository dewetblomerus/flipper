# Design notes

- Transitions live in one place so the allowed path stays obvious.
- Canned descriptions and the prompts live in the database so a person can edit them.
- Every save in the web UI rewrites that table's JSON file in `server/priv/repo/seeds/`, for git. Seeds fill each empty table from its file, so `mix ecto.reset` restores them. A release uses `SEEDS_DIR` and `/app/bin/seed`.
- Every page but `/prompts` sends the person to create the first missing prompt, at `/prompts/new?slug=…`.
- Claude answers in a JSON schema, so a choice is always an existing canned title.
- `Descriptions.compose/1` alone builds `drafts.description`: the canned body, then Claude's personalization.
- Calls to Nifty are serial. A call that gets no answer is not repeated.
- A person reviews each draft before it goes to Nifty, and publishes it there.
- A refused Nifty sign-in sends nothing until a person reconnects.
- The automated steps are the sticky-note reading, the photo grouping, titles, the description choice and personalization, the listing details, the daily Nifty check, and the daily photo cleanup. Further automations are new states and jobs.
- Runs on one laptop and serves the LAN. One database holds everything.

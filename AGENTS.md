# Agents

## Nifty

- Human approval steps keep listings in a person's hands.
- Keep traffic minimal, serial, and paced.
- A refused sign-in sends nothing until a person reconnects.
- Ask before sending a live request by hand.
- Tests stub every request. Restore application env rather than deleting it.

## Logs

- For a bug on the Pi, fetch `$FLIPPER_URL/logs` ([parameters](docs/logs.md)).
- `mise.local.toml` sets `FLIPPER_URL`. Keep its value out of the repo.

## Dependencies

- `mix hex.audit` runs in the pre-commit hook and blocks the commit.
- Upgrade every package it flags with `mix deps.update <package>`, then commit the lock change.

## Documentation

Never document things we did not do, or decisions we did not make. There are not enough particles in the universe to represent all the documentation we could write about what this app is not.

Never document what something used to be, or how it used to work. Document how it works now. Document future work in the present tense, with a `# To-do` heading above it. Implementing that work deletes the heading.

# Nifty

Flipper sends drafts through [Nifty's MCP server](https://docs.nifty.ai/mcp-server/mcp-server). `mix nifty` tests that server ([findings](https://github.com/dewetblomerus/flipper/issues/22)).

Flipper's unattended traffic is lighter than the agent use the server is built for.

## Sign-in

A person connects on `/nifty`. Nifty redirects back to `/nifty/callback` on the host in `PHX_HOST`. The sign-in is saved in `NIFTY_DIR`, or `~/.config/flipper/nifty/` in dev.

Until a person connects, every page shows a Connect Nifty banner.

A daily job makes one read call, which finds a dead sign-in. Nifty refuses a sign-in by answering a token refresh with 400 or 401, or a call with 401. Flipper then shows a Reconnect Nifty banner on every page, sends one Pushover alert, and sends Nifty nothing until a person reconnects.

## Sending a draft

Send to Nifty makes one item with eBay and Poshmark drafts:

1. `create_draft_item` with the title, description, condition, price, and SKU. The item id is saved as soon as Nifty answers.
2. `get_photo_upload_url` and a `PUT` for each item photo, never the note. HEIC is converted to JPEG.
3. A read that confirms every listing is a draft.
4. `edit_item`, then `apply_item_edits_action` unless it would republish.
5. A read that confirms the photos.

Category, shipping, policies, and Poshmark's size and original price are filled in Nifty, where a person publishes.

Sends are serial, with a second between calls. Nothing is retried on its own. Sending again reuses the saved item, and stages the draft's current fields. A create with no answer may have made the item, so the page asks a person to check Nifty before sending again.

## Command line

`mix nifty` runs from `server/` and does not start Flipper. It shares the dev sign-in. Tool schemas and the check log sit beside it.

```sh
mix nifty login   # open the printed URL in a browser on the same machine
mix nifty check   # now, the next day, and a week later
mix nifty tools   # save every tool's input schema to tools.json
mix nifty call search_categories args.json
```

`checks.log` records each check, with the days since sign-in.

`call` allows reads, `create_draft_item`, `get_photo_upload_url`, and `edit_item`. It refuses publishing, applying edits, and every other tool. Delete test items in Nifty by hand.

## Drafts

- `create_draft_item` takes no photos or category.
- Adding them takes `edit_item`, then `apply_item_edits_action`. On a draft, applying saves without publishing. On a live listing, it changes the listing.
- A sign-in with scope `mcp:read offline_access` can create drafts.
- A photo takes `get_photo_upload_url`, a `PUT` of the file to the returned address, then its upload ID in `edit_item`.
- `photos` in `edit_item` is the whole list, in display order.
- Category and policies are set on each marketplace listing. Poshmark also needs an original price.
- `set_ready_to_list_action` succeeds only when every draft could publish. It publishes nothing.

# To-do

- Suggest each listing's category and fill its required attributes.
- Delete a sent draft's photo folder 7 days after `nifty_sent_at`.

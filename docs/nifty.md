# Nifty test

A test of whether Flipper can send drafts through [Nifty's MCP server](https://docs.nifty.ai/mcp-server/mcp-server) instead of eBay's private API ([issue](https://github.com/dewetblomerus/flipper/issues/22)).

It runs from `server/` and does not start Flipper. The sign-in, tool schemas, and check log are in `~/.config/flipper/nifty/`, outside git.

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

- Ask `hello@nifty.ai` whether a personal server may call the MCP server unattended, and the rate limits.
- Record the findings and the Nifty or eBay decision on the issue.

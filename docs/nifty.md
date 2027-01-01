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

# To-do

- Ask `hello@nifty.ai` whether a personal server may call the MCP server unattended, and the rate limits.
- Upload two photos to a test draft and attach them in order.
- Read the draft back and compare every field.
- Record the findings and the Nifty or eBay decision on the issue.

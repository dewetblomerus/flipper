# Flipper

A small Phoenix LiveView + PostgreSQL app that prepares marketplace listings for a personal flipping workflow. It automates one step at a time. Earlier steps stay as they are.

## What it does

Photos shared from an Android phone land in an uploads inbox, where each sticky note closes a group of item photos that becomes a draft. Claude titles it, chooses and personalizes a canned description, and picks its categories and policies. A person connects Flipper to [Nifty](https://nifty.ai) on `/nifty`, then reviews each draft and sends it there as eBay and Poshmark drafts.

### States

1. `grouped`: the draft has its photos and note
2. `titled`: ready for a person's review
3. `sending`: on its way to Nifty
4. `sent`: in Nifty

A failed send returns a draft to `titled`.

## Docs

- [Stack](docs/stack.md)
- [Design notes](docs/design.md)
- [Drafts](docs/drafts.md)
- [LLM calls](docs/llm.md)
- [Logs](docs/logs.md), for debugging the Pi over HTTP
- [Entity relationship diagram](docs/erd.md)
- [Nifty](docs/nifty.md)

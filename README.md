# Flipper

A small Phoenix LiveView + PostgreSQL app that prepares marketplace listings for a personal flipping workflow. It automates one step at a time. Earlier steps stay as they are.

## What it does

Photos shared from an Android phone land in an uploads inbox, where each sticky note closes a group of item photos that becomes a titled draft. A person connects Flipper to [Nifty](https://nifty.ai) on `/nifty`, then reviews each phone draft and sends it there as eBay and Poshmark drafts. Each draft moves through an explicit state machine. The automated transitions crop the first photo toward a square around the subject, brighten it, and have Claude choose a canned description. Other steps are manual.

A person reviews the processed photo and the description.

### States

1. `started` — the draft exists
2. `awaiting_sku` — the draft lacks photos or a SKU
3. `photos_taken` — raw photos are available
4. `photo_edits_drafted` — the photo edit and the description are ready for review
5. `photo_edits_approved` — the photo pick is approved
6. `finished` — the draft is listed

A draft made from phone photos goes `grouped`, `titled`, `sending`, then `finished`.

The current state is a name. A transition adds a state name or returns to an earlier one. Drafts already past that point stay where they are.

## Docs

- [Stack](docs/stack.md)
- [Design notes](docs/design.md)
- [Drafts](docs/drafts.md)
- [Entity relationship diagram](docs/erd.md)
- [Nifty](docs/nifty.md)

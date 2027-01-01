# Flipper

A small Phoenix LiveView + PostgreSQL app that prepares eBay listings for a personal flipping workflow. It automates one step at a time. Earlier steps stay as they are.

## What it does

Photos shared from an Android phone land in an uploads inbox, where each sticky note closes a group of item photos that becomes a titled draft. Drafts are imported from the Seller Hub drafts list, or created by pasting an eBay draft URL. A job then reads the title, Custom label (SKU), and photos from Seller Hub. Photo work waits for both a SKU and photos. Each draft moves through an explicit state machine. The automated transitions crop the first photo toward a square around the subject, brighten it, draft the removal of optional eBay fields, and have Claude choose a canned description. Other steps are manual.

An approval step sits between the processed photo and any write to eBay. Nothing is uploaded until it has been reviewed. The same approval saves the description and removes the drafted fields from the eBay draft.

### States

1. `started` — the draft exists
2. `awaiting_sku` — the Seller Hub draft was read without both photos and a SKU
3. `photos_taken` — raw photos are available
4. `photo_edits_drafted` — the photo edit and the description are ready for review
5. `photo_edits_approved` — the photo pick is approved
6. `field_removals_drafted` — the optional fields are drafted for removal
7. `field_removals_approved` — the eBay update is approved
8. `finished` — the eBay draft is updated

A draft made from phone photos has two states of its own: `grouped`, then `titled`.

The current state is a name. A transition adds a state name or returns to an earlier one. Drafts already past that point stay where they are.

## Docs

- [Stack](docs/stack.md)
- [Design notes](docs/design.md)
- [Drafts](docs/drafts.md)
- [eBay draft API](docs/ebay/README.md)
- [Entity relationship diagram](docs/erd.md)
- [Nifty test](docs/nifty.md)

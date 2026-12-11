# Design notes

- Transitions live in one place so the allowed path stays obvious.
- The photo edit job is independent of other workers.
- Subject crop uses local Grounding DINO to find the subject, then crops the original. Only the first photo is cropped. The background stays.
- The subject is the best match for the draft title joined with every match for "product". A "product" match over 80% of the photo's area is the scene and is left out.
- Only a 3:4 or 4:3 photo is cropped. Any other shape is already cropped and keeps its whole frame.
- The crop never cuts the subject or adds pixels.
- The crop keeps a margin of 5% of the subject's longest side, as far as the photo reaches.
- The crop is as close to square as those two rules and the photo allow.
- A new edit is 10% brighter than the original. Each brightness step is 10 points, from 50% to 200% of the original.
- Every change renders the edit from the original: crop to the subject box, then brightness, then rotation. No change builds on an earlier edit.
- Reading and writing a Seller Hub draft use the seller's session. No public eBay API edits a draft; Flipper uses the [private one](ebay/README.md). Every write to eBay stays behind an approval, and each approval is a draft state.
- The photo pick also approves every drafted field removal.
- One job saves the photo and the field removals to eBay in one request.
- Every request that carries the eBay cookie, anywhere in the application, goes through the `ebay_cookie_requests` Oban queue. It has a limit of 1 per node.
- `ebay_cookie_requests` has a jittered 10s dispatch cooldown, so its jobs start at least 5s apart.
- Writes to eBay run first, then a person's reads, then unattended reads.
- The automated steps are the drafts import, the photo edit, and the field removals. Further automations are new states and jobs.
- Single household, and strictly single tenant. One database is the whole business. A multi-tenant SaaS is a rewrite on a fresh database.

# To-do

## Permissions

A permission limits which human step a user can perform. An outsourced worker receives only that step.

## Descriptions

- Canned descriptions live in the database so a person can edit them, each with its own personalize prompt. Seeds fill an empty table.
- The choose and personalize prompts live in code, one place each.
- The AI answers in a JSON schema, so a choice is always an existing canned title.
- One function builds `drafts.description` from the draft. Personalization, or a sentence appended to the body, changes only that function and its job.

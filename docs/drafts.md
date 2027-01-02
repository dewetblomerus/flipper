# Drafts

A draft starts from photos shared from a phone.

## Shared photos

Chrome on Android installs Flipper from `manifest.webmanifest`, which puts Flipper in the share menu. Sharing photos posts them to `POST /share`, up to 500 MB at once. The originals are saved to the uploads inbox, `uploads/inbox/`, as photos without a draft, and `/share` says how many were saved. JPEG, PNG, WebP, and HEIC are accepted. The post carries no CSRF token, so a post from another website is refused. Installing and sharing need HTTPS.

Each saved photo queues one job that sends it to Claude Haiku with the `sticky_note` prompt. The answer says whether the photo is a sticky note, with all the note's text, and its SKU, price, and condition where the note gives them. `/photos` lists the inbox. Its Show photos in drafts switch, off by default and kept in the URL as `?drafted=true`, adds the photos of drafts after the inbox, each with a link to its draft. The page shows each photo as Reading, Item, Note with those details, or the error with Retry. Each minute, an unread photo with no job left to run it gets an error, so Retry shows. A photo over 7.5 MB or 8000 px on a side is sent as a JPEG 2576 px on its long side. The file stays as it is.

Each inbox photo can be deleted: one from its page, `/photos/:id`, or several by selecting them on `/photos`. Both ask for confirmation, then remove the photo and its file for good. A draft's photos are deleted with their draft, or [after it is sent](#review-and-send).

## Grouping

In capture order, a sticky note closes the group of item photos before it, and each group becomes a draft in `grouped`. Grouping stops at the first unread photo, which could be a note. Photos after the last note wait in the inbox for a later upload. A note with no item photos before it stays in the inbox, and `/photos` says so. Grouping runs after each photo is read, and each minute.

The draft takes the note's SKU and price, and its condition where the words name one of Nifty's, such as Like new. The note's own words stay on its photo, which belongs to the draft and is not one of its item photos. The photos move to `uploads/drafts/<folder>/`, where `folder` is a UUIDv7 saved on the draft. They are linked there first, and leave the inbox once the database points to them.

One job sends up to 24 item photos, each at most 1568 px on a side, with the note's text and condition and the `title` prompt to Claude. The title is at most 80 characters, and the draft moves to `titled`. `/drafts/:id` shows the title, the note, and the item photos, or Writing title, or the error with Retry.

The title, describe, and personalization calls get the note quoted, as written by the human listing expert, and their system prompts say to trust it over the photos, follow its directions, and never write the SKU, price, or bin numbers.

## Descriptions

A titled draft has one describe job, a single call that chooses the canned description, personalizes it, and guesses the eBay and Poshmark category paths. Its system prompt has the `classification` prompt under Choosing the Description, the `personalization` prompt under Overall Goal & Directions, then Categories and fixed System Rules (plain text, no HTML, markdown, or emoji). It sends the title, the note, the first item photo, and each canned description's title, body, and `personalize_prompt`. The answer's schema allows only those titles. New! is the fallback. `/drafts/:id` shows the chosen description with a select to change it. It shows Choosing description until a description is chosen, or the error with Retry. Claude's choice never replaces a person's.

A person's pick starts one personalization job. Its system prompt has up to three sections, each under a heading: Overall Goal & Directions (the `personalization` prompt), Product Category Information (the chosen description's `personalize_prompt`, left out when empty), and System Rules. It sends the title, the note, the canned body, and the first item photo. Claude writes one or two sentences about the item, and they follow the canned body in `drafts.description`. A changed canned description clears it until the new sentences arrive. The description holds at most 1,500 characters, Nifty's limit. A longer one fails personalization, which shows the error with Retry.

`/descriptions` edits the canned descriptions.

## Listing details

The describe job's category guesses start [one job](nifty.md#listing-details) that picks the categories, shipping policy, and required fields.

## Review and send

`/drafts` lists each unsent draft with its first photo, furthest state first, then oldest. Its Show drafts sent to Nifty switch, off by default and kept in the URL as `?sent=true`, adds sent drafts after them, latest sent first. The list updates as drafts change. `/drafts/:id` opens one.

`/` shows one pending decision at a time as that draft's page: drafts to send, oldest first. A draft is offered once its description and listing details are done, or have failed. The page keeps a decision while its draft stays `titled`, then shows the next. With none pending, it says Nothing to decide until one arrives.

`/drafts/:id` shows a `titled` draft's title, SKU, price, condition, description, note, and item photos. Edit changes the title, description, price, SKU, and condition. It waits until Claude has finished the description. Changing the canned description replaces an edited one.

Send to Nifty needs a title, description, SKU, price, condition, eBay and Poshmark categories, shipping policy, and 1 to 24 item photos. The page says what is missing. It moves the draft to `sending`, and `/` shows the next one. [One job](nifty.md#sending-a-draft) sends it and moves it to `sent`, where its page links to the item in Nifty. A failed send returns the draft to `titled` with the error.

A daily job deletes the photo folder of each draft sent more than 7 days ago, going by `nifty_sent_at`. The draft and its photo rows stay. Its pages show the note's text and say the photos are deleted. An unsent draft keeps its photos.

A draft can be deleted from its page, or several at once by selecting them on `/drafts`. Both ask for confirmation, then remove the draft, its photos and their files for good, and cancel its jobs. Nothing is sent to Nifty, and an item already there stays. A draft in `sending` cannot be deleted.

# To-do

## Published listing

A published eBay listing is a `listings` row with `ebay_listing_id`. It references the draft.

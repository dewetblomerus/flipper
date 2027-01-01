# Drafts

A person pastes an eBay draft URL. Flipper reads `draft_id` or `draftId` from the query string and creates one draft in `started`. The stored value is `drafts.ebay_draft_id`.

While no eBay cookie is saved, or after eBay rejects it, a banner atop every page says to ask De Wet to refresh it, with eBay's reason. Nothing is blocked. Any request answered with a sign-in redirect, a browser check, 401, 403, or 429 rejects it. No server then sends eBay anything, photo downloads included, until a cookie is saved. Saving a cookie enqueues a job for each failed read and eBay update. Those reads are unattended. The [extension](../extension/README.md) saves one each time the Seller Hub drafts page loads in Chrome: it posts that page's Cookie header to `POST /api/ebay_cookie` with `EXTENSION_TOKEN`. While `EXTENSION_TOKEN` is unset, the server refuses it. The extension also asks `POST /api/ebay_cookie/reload` every second. While a cookie is needed, Flipper answers yes at most once every 5 minutes, recorded in `ebay_cookie.reloaded` beside the cookie. The extension then reloads an open drafts tab, or opens one in the background. That request stays out of the log. The banner's Open eBay drafts button opens that page in a new tab, and the banner hides once the extension saves the cookie. Flipper then says the cookie is saved, for 2 seconds. A normal-priority Pushover notification says the cookie is missing or rejected, once per need, when the need has lasted a minute, so it goes out only when the extension did not save a new cookie. The app does not start without `PUSHOVER_TOKEN` and `PUSHOVER_USER`.

The cookie is saved to `~/code/flipper/ebay_cookie`, or `/code/flipper/ebay_cookie` without a home directory. A release uses `EBAY_COOKIE_PATH`. A rejection is saved beside it in `ebay_cookie.rejected`: the cookie's digest, eBay's status, and the reason. A file holding only the digest rejects too. Every worktree's server uses both files and notices a change within a second. The first server to alert creates `ebay_cookie.alerted` beside them, so the others stay quiet. A saved cookie removes it.

Flipper also reads the Seller Hub drafts list hourly, as each server starts, and on Refresh Drafts: one request for up to 200 drafts. The start read also checks the cookie. `IMPORT_DRAFTS=false` turns off the hourly and start reads. A server whose cookie is missing or rejected reads nothing. The list needs its photo and Custom label (SKU) columns.

Each unknown draft is added. One listed with both a SKU and a photo gets an unattended read. Any other waits unread in `awaiting_sku` with the listed title and SKU, and is read once the list shows both. An import queues a draft's read at most once a day, and leaves a failed read to Refresh or a saved cookie. An import never writes to eBay.

Pasting or refreshing a draft whose unattended read is waiting raises it to a person's [priority](design.md).

An Oban job reads the Seller Hub draft with the saved cookie. It stores the title and the Custom label (SKU). A draft with both a SKU and photos downloads every photo at eBay's largest size and moves to `photos_taken`. Any other draft moves to `awaiting_sku` with no photos saved. Refresh on `/drafts/:id` reads the Seller Hub draft again when the draft has no photos.

Each read keeps every module as the draft's snapshot, with photos as URLs, replacing the one before. The read that brings the photos is the last, so its snapshot holds every photo and field before Flipper changes them. A read must include item specifics and the title module.

`photos_taken` starts one edit job for the first photo. The job finds the subject and crops that original photo toward a square, keeping a margin around the subject. A photo that is not 3:4 or 4:3 keeps its whole frame. The job brightens the result by 10%. The background stays. It stores the edited file, the subject box, the brightness, and the rotation. Later photos are not cropped. When the first photo has an edit and the description is chosen and personalized, the draft moves to `photo_edits_drafted`. `/drafts/:id` shows the title and the first photo's original beside its edit. Until that job finishes, the edit side shows Editing. Redo edit clears the first photo's edit, the chosen description, and its personalization, and runs the edit and choice jobs again. The draft returns to `photos_taken` until all three finish. While the pick is open, the two Brightness buttons (minus and plus) change the edit's brightness by 10 points, and Rotate left and Rotate right turn it a quarter turn. Each renders the edit from the original at once. The draft stays in `photo_edits_drafted`.

Sell similar fills fields that can be wrong, so Flipper drafts their removal: each filled item specific eBay groups as Recommended or Additional, the subtitle, and the UPC. Required specifics, Brand, read-only specifics, and every other field stay. `/drafts/:id` lists the drafted removals below the photo.

`photos_taken` also starts one choice job, separate from the photo edit. It sends the classification prompt, the title, the snapshot's selected condition, the first original photo, and the canned description titles to Claude. The answer's schema allows only those titles. New! is the fallback. `/drafts/:id` shows the chosen description below the photo, with a select to change it. It shows Choosing description until a description is chosen, or the error with Retry. Claude's choice never replaces a person's.

Each chosen description, Claude's or a person's, starts one personalization job. Its system prompt has up to three sections, each under a heading: Overall Goal & Directions (the personalization prompt), Product Category Specific Details (the chosen description's `personalize_prompt`, left out when empty), and System Rules (fixed: plain text, no HTML, markdown, or emoji). It sends the title, the snapshot's selected condition, category, and filled required item specifics, the canned body, and the first original photo. Claude writes one or two sentences about the item, and they follow the canned body. A changed description drops the old sentences and personalizes again. `/drafts/:id` shows the canned body followed by those sentences, or Personalizing, or the error with Retry.

The person picks one side of the first photo. That pick is `photos.use_edited`, and it approves the photo, the chosen description, and every drafted removal. A draft without a chosen and personalized description refuses the pick. The pick writes `drafts.description`, and the draft passes through `photo_edits_approved` and `field_removals_drafted` to `field_removals_approved`, and the pick and the edit are locked. A draft without a snapshot refuses the pick.

One Oban job then saves the Seller Hub draft in one request with the saved cookie. A picked edit is uploaded first and saved as the first photo. The approved fields are emptied. The description is saved as HTML, a paragraph per blank-line-separated block. The job reads the draft back to confirm the fields are empty and the description is saved, and moves it to `finished`. With the original picked, nothing to remove, and no description, it finishes without a request. `/drafts/:id` shows Updating the eBay draft, eBay draft updated, or the last error with Retry.

Each minute, an approved eBay update with no job left to run it gets an error, so Retry shows.

See [eBay draft API](ebay/README.md).

`ebay_draft_id` identifies the Seller Hub draft. eBay assigns the published listing id when the listing is created: [ItemID](https://developer.ebay.com/Devzone/XML/docs/Reference/eBay/types/ItemType.html#ItemID) on the Trading API, and [listingId](https://developer.ebay.com/api-docs/sell/inventory/resources/offer/methods/publishOffer) when an Inventory API offer is published. A sell-similar URL carries this draft's id, not the source listing's item id.

Pasting an id that already exists opens that draft.

`/drafts` lists each unfinished draft with its first photo, furthest state first, then oldest eBay listing, and updates as drafts change. Refresh Drafts queues an import as a person's read, taking over a waiting unattended one. One import job waits or runs at a time. The page shows Refreshing, then the result. `/drafts/new` pastes a URL. `/drafts/:id` opens one. `/descriptions` edits the canned descriptions.

`/` shows one pending decision at a time as that draft's page, oldest draft first. A draft in `photo_edits_drafted` has a photo pick pending. The page keeps a decision while it is pending, then shows the next. With none pending, it says Nothing to decide until one arrives.

## Shared photos

Chrome on Android installs Flipper from `manifest.webmanifest`, which puts Flipper in the share menu. Sharing photos posts them to `POST /share`, up to 500 MB at once. The originals are saved to the uploads inbox, `uploads/inbox/`, as photos without a draft, and `/share` says how many were saved. JPEG, PNG, WebP, and HEIC are accepted. The post carries no CSRF token, so a post from another website is refused. Installing and sharing need HTTPS.

Each saved photo queues one job that sends it to Claude Haiku with the `sticky_note` prompt. The answer says whether the photo is a sticky note, with all the note's text, and its SKU, price, and condition where the note gives them. `/photos` lists the inbox, then the photos of phone drafts with a link to each draft. It shows each photo as Reading, Item, Note with those details, or the error with Retry. Each minute, an unread photo with no job left to run it gets an error, so Retry shows. A photo over 7.5 MB or 8000 px on a side is sent as a JPEG 2576 px on its long side. The file stays as it is.

## Phone drafts

In capture order, a sticky note closes the group of item photos before it, and each group becomes a draft in `grouped`. Grouping stops at the first unread photo, which could be a note. Photos after the last note wait in the inbox for a later upload. A note with no item photos before it stays in the inbox, and `/photos` says so. Grouping runs after each photo is read, and each minute.

The draft takes the note's SKU. The note's price, condition, and text stay on its photo, which belongs to the draft and is not one of its item photos. The photos move to `uploads/drafts/<folder>/`, where `folder` is a UUIDv7 saved on the draft. They are linked there first, and leave the inbox once the database points to them.

One job sends up to 24 item photos, each at most 1568 px on a side, with the note's text and condition and the `title` prompt to Claude. The title is at most 80 characters, and the draft moves to `titled`. `/drafts/:id` shows the title, the note, and the item photos, or Writing title, or the error with Retry. A phone draft has no `ebay_draft_id` and no photo edit, and nothing sends it to eBay.

# To-do

## Published listing

A published eBay listing is a `listings` row with `ebay_listing_id`. It references the draft. `ebay_listing_id` is a separate name from `ebay_draft_id`.

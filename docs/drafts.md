# Drafts

A new draft starts from [phone photos](#phone-drafts).

A draft in `photos_taken` has one edit job for the first photo. The job finds the subject and crops that original photo toward a square, keeping a margin around the subject. A photo that is not 3:4 or 4:3 keeps its whole frame. The job brightens the result by 10%. The background stays. It stores the edited file, the subject box, the brightness, and the rotation. Later photos are not cropped. When the first photo has an edit and the description is chosen and personalized, the draft moves to `photo_edits_drafted`. `/drafts/:id` shows the title and the first photo's original beside its edit. Until that job finishes, the edit side shows Editing. Redo edit clears the first photo's edit, the chosen description, and its personalization, and runs the edit and choice jobs again. The draft returns to `photos_taken` until all three finish. While the pick is open, the two Brightness buttons (minus and plus) change the edit's brightness by 10 points, and Rotate left and Rotate right turn it a quarter turn. Each renders the edit from the original at once. The draft stays in `photo_edits_drafted`.

It also has one choice job, separate from the photo edit. It sends the classification prompt, the title, the snapshot's selected condition, the first original photo, and the canned description titles to Claude. The answer's schema allows only those titles. New! is the fallback. `/drafts/:id` shows the chosen description below the photo, with a select to change it. It shows Choosing description until a description is chosen, or the error with Retry. Claude's choice never replaces a person's.

Each chosen description, Claude's or a person's, starts one personalization job. Its system prompt has up to three sections, each under a heading: Overall Goal & Directions (the personalization prompt), Product Category Specific Details (the chosen description's `personalize_prompt`, left out when empty), and System Rules (fixed: plain text, no HTML, markdown, or emoji). It sends the title, the snapshot's selected condition, category, and filled required item specifics, the canned body, and the first original photo. Claude writes one or two sentences about the item, and they follow the canned body. A changed description drops the old sentences and personalizes again. `/drafts/:id` shows the canned body followed by those sentences, or Personalizing, or the error with Retry.

The person picks one side of the first photo. That pick is `photos.use_edited`, and it approves the photo and the chosen description. A draft without a chosen and personalized description refuses the pick. The pick writes `drafts.description`, moves the draft to `photo_edits_approved`, and locks the pick and the edit.

`/drafts` lists each unfinished draft with its first photo, furthest state first, then oldest eBay listing, and updates as drafts change. `/drafts/:id` opens one. `/descriptions` edits the canned descriptions.

`/` shows one pending decision at a time as that draft's page: phone drafts to send, then photo picks, oldest draft first in each. A phone draft is offered once its description is written, or has failed. A draft in `photo_edits_drafted` has a photo pick pending. The page keeps a decision while its draft stays in that state, then shows the next. With none pending, it says Nothing to decide until one arrives.

A draft can be deleted from its page, or several at once by selecting them on `/drafts`. Both ask for confirmation, then remove the draft, its photos and their files for good, and cancel its jobs. Nothing is sent to Nifty, and an item already there stays. A draft in `sending` cannot be deleted.

## Shared photos

Chrome on Android installs Flipper from `manifest.webmanifest`, which puts Flipper in the share menu. Sharing photos posts them to `POST /share`, up to 500 MB at once. The originals are saved to the uploads inbox, `uploads/inbox/`, as photos without a draft, and `/share` says how many were saved. JPEG, PNG, WebP, and HEIC are accepted. The post carries no CSRF token, so a post from another website is refused. Installing and sharing need HTTPS.

Each saved photo queues one job that sends it to Claude Haiku with the `sticky_note` prompt. The answer says whether the photo is a sticky note, with all the note's text, and its SKU, price, and condition where the note gives them. `/photos` lists the inbox. Its Show photos in drafts switch, off by default and kept in the URL as `?drafted=true`, adds the photos of phone drafts after the inbox, each with a link to its draft. The page shows each photo as Reading, Item, Note with those details, or the error with Retry. Each minute, an unread photo with no job left to run it gets an error, so Retry shows. A photo over 7.5 MB or 8000 px on a side is sent as a JPEG 2576 px on its long side. The file stays as it is.

Each inbox photo can be deleted: one from its page, `/photos/:id`, or several by selecting them on `/photos`. Both ask for confirmation, then remove the photo and its file for good. A draft's photos are deleted only with their draft.

## Phone drafts

In capture order, a sticky note closes the group of item photos before it, and each group becomes a draft in `grouped`. Grouping stops at the first unread photo, which could be a note. Photos after the last note wait in the inbox for a later upload. A note with no item photos before it stays in the inbox, and `/photos` says so. Grouping runs after each photo is read, and each minute.

The draft takes the note's SKU and price, and its condition where the words name one of Nifty's, such as Like new. The note's own words stay on its photo, which belongs to the draft and is not one of its item photos. The photos move to `uploads/drafts/<folder>/`, where `folder` is a UUIDv7 saved on the draft. They are linked there first, and leave the inbox once the database points to them.

One job sends up to 24 item photos, each at most 1568 px on a side, with the note's text and condition and the `title` prompt to Claude. The title is at most 80 characters, and the draft moves to `titled`. `/drafts/:id` shows the title, the note, and the item photos, or Writing title, or the error with Retry. A phone draft has no `ebay_draft_id` and no photo edit.

The title, choice, and personalization calls get the note quoted, as written by the human listing expert, and their system prompts say to trust it over the photos, follow its directions, and never write the SKU, price, or bin numbers.

A titled draft gets its description from the same choice and personalization jobs, prompts, and select as above. Claude is told the title, the note's text, and its condition, where the note has them, and is sent the first item photo, never the note. The blurb's arrival writes `drafts.description`. A changed canned description clears it until the new blurb arrives. The description holds at most 1,500 characters, Nifty's limit. A longer one fails personalization, which shows the error with Retry.

## Review and send

`/drafts/:id` shows a `titled` draft's title, SKU, price, condition, description, note, and item photos. Edit changes the title, description, price, SKU, and condition. It waits until Claude has finished the description. Changing the canned description replaces an edited one.

Send to Nifty needs a title, description, SKU, price, condition, and 1 to 24 item photos. The page says what is missing. It moves the draft to `sending`, and `/` shows the next one. [One job](nifty.md#sending-a-draft) sends it and moves it to `finished`, where its page links to the item in Nifty. A failed send returns the draft to `titled` with the error.

# To-do

## Published listing

A published eBay listing is a `listings` row with `ebay_listing_id`. It references the draft. `ebay_listing_id` is a separate name from `ebay_draft_id`.

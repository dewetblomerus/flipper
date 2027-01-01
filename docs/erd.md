# Entity relationship diagram

```mermaid
erDiagram
    drafts ||--o{ photos : has
    drafts ||--o| draft_snapshots : keeps
    canned_descriptions ||--o{ drafts : "chosen for"

    prompts {
        bigint id PK
        string slug UK "not null"
        text body "not null"
        datetime inserted_at
        datetime updated_at
    }

    drafts {
        bigint id PK
        string ebay_draft_id UK
        string folder UK
        string title
        string title_error
        string sku
        string state "not null"
        string fetch_error
        datetime import_read_at
        datetime listed_at
        string[] approved_removals
        string ebay_error
        bigint canned_description_id FK
        text description
        string description_error
        string personalization
        string personalization_error
        datetime inserted_at
        datetime updated_at
    }

    canned_descriptions {
        bigint id PK
        string title UK "not null"
        text body "not null"
        text personalize_prompt
        datetime inserted_at
        datetime updated_at
    }

    photos {
        bigint id PK
        bigint draft_id FK
        integer position
        datetime captured_at
        string original_path "not null"
        string original_content_type "not null"
        string edited_path
        string edited_content_type
        integer subject_left
        integer subject_top
        integer subject_width
        integer subject_height
        integer brightness_percent "not null"
        integer rotation "not null"
        boolean use_edited
        string edited_ebay_url
        datetime replaced_on_ebay_at
        boolean has_note
        text note_text
        text note_sku
        decimal note_price
        text note_condition
        text classification_error
        datetime inserted_at
        datetime updated_at
    }

    draft_snapshots {
        bigint id PK
        bigint draft_id FK,UK "not null"
        jsonb modules "not null"
        datetime inserted_at
    }
```

## Notes

- Primary keys are `bigint`. Timestamps are UTC instants (`utc_datetime_usec`).
- `drafts.state` is the current state name: `started`, `awaiting_sku`, `grouped`, `titled`, `photos_taken`, `photo_edits_drafted`, `photo_edits_approved`, `field_removals_drafted`, `field_removals_approved`, `finished`. Allowed moves live in code. A transition adds a state name or returns to an earlier one. Drafts already past that point stay where they are.
- A draft in `started` has not been read from eBay yet. `awaiting_sku` means eBay showed it without both photos and a SKU. `title` and `sku` may be empty.
- `drafts.sku` is the Seller Hub Custom label.
- `drafts.fetch_error` is the last failed read of the Seller Hub draft. A successful read clears it.
- `drafts.import_read_at` is when an import last queued the draft's read.
- `drafts.listed_at` is when eBay created the draft, from the drafts list. It is null until an import lists the draft.
- `drafts.approved_removals` holds the eBay field names approved for removal. `ebay_error` is the last failed eBay update. Retry clears it.
- `draft_snapshots.modules` is the Seller Hub draft as the fetch job last read it, keyed by eBay module name, without upload tokens. A draft has at most one. Deleting a draft deletes it.
- `drafts.ebay_draft_id` is the Seller Hub `draft_id`, from a pasted eBay draft URL or the drafts list. It is unique. See [Drafts](drafts.md).
- A draft made from phone photos has a `folder`, the UUIDv7 that names its photo directory. Every draft has a `folder` or an `ebay_draft_id`, and a check constraint enforces that.
- A phone draft starts in `grouped` and moves to `titled` when Claude writes its title. `title_error` is the last failed title. Retry clears it.
- A phone draft's note is its photo with `has_note`, at the last `position`.
- `photos.position` is unique per draft. Deleting a draft deletes its photos.
- A photo without a draft is in the uploads inbox. `draft_id` and `position` are both null or both set.
- `photos.captured_at` is when a shared photo was taken, from its EXIF data. A time without an offset is read as UTC. It is null when the file has none.
- `original_path` and `edited_path` are disk paths. The original is never replaced. The edit job crops that original to the subject box, brightens it, and writes `edited_path` and `edited_content_type`. The background stays. A rework overwrites the edit in place.
- `brightness_percent` is the edit's brightness as a percentage of the original, 110 on a new edit. `rotation` is its clockwise turn: 0, 90, 180, or 270.
- The subject box is `subject_left`, `subject_top`, `subject_width`, and `subject_height`, in pixels of the original. It is the crop: the subject, its margin, and the surroundings that bring it toward a square. An already cropped photo stores its whole frame. Width and height count pixels. All four are null, or all four are present with width and height greater than zero. A check constraint enforces that. The crop reuses this box.
- `photos.use_edited` is true when the person picks the edit and false when they pick the original. It stays null until they choose. The pick approves the photo and the removals.
- `edited_ebay_url` is the eBay-hosted copy of the approved edit. `replaced_on_ebay_at` is when the Seller Hub draft saved it as the first photo.
- An approved draft sends `edited_path` to eBay only when `use_edited` is true.
- A draft reaches `photos_taken` from `started` or `awaiting_sku` only with both photos and a SKU.
- Reaching `photos_taken` enqueues one Oban edit job for the first photo. Later photos are not cropped. The draft moves to `photo_edits_drafted` when that photo has an edit and the description is chosen and personalized.
- Seeds fill each empty table from its file in `server/priv/repo/seeds/`. Seeds never overwrite.
- `photos.has_note` says whether the photo is a sticky note, and is null until Claude answers. `note_text`, `note_sku`, `note_price`, and `note_condition` are what the note says, each null when it doesn't. `classification_error` is the last failed classification. Retry clears it.
- `prompts.slug` is `classification`, `personalization`, `sticky_note`, or `title`. The app reads prompts by slug. The slug is set on create only.
- `canned_descriptions.personalize_prompt` follows the personalization prompt.
- `drafts.canned_description_id` holds Claude's choice or a person's change. Deleting the canned description sets it to null.
- `drafts.description` is the text saved to eBay. The pick writes it.
- `drafts.description_error` is the last failed choice. Retry clears it.
- `drafts.personalization` is Claude's sentences for the chosen description. A new description clears it.
- `drafts.personalization_error` is the last failed personalization. Retry clears it.

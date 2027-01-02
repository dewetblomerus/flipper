# Entity relationship diagram

```mermaid
erDiagram
    drafts ||--o{ photos : has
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
        string folder UK "not null"
        string title
        string title_error
        string sku
        string state "not null"
        decimal price
        string condition
        string nifty_item_id UK
        string nifty_error
        datetime nifty_create_started_at
        datetime nifty_sent_at
        bigint canned_description_id FK
        text description
        string description_error
        string personalization
        string personalization_error
        string ebay_category_guess
        string poshmark_category_guess
        string ebay_category_id
        string ebay_category
        string poshmark_category_id
        string poshmark_category
        string shipping_policy_id
        string shipping_policy
        map listing_choices
        map listing_attributes
        string listing_error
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
        boolean has_note
        text note_text
        text note_sku
        decimal note_price
        text note_condition
        text classification_error
        datetime inserted_at
        datetime updated_at
    }
```

## Notes

- Primary keys are `bigint`. Timestamps are UTC instants (`utc_datetime_usec`).
- `drafts.state` is the current state: `grouped`, `titled`, `sending`, or `sent`, which a check constraint enforces. Allowed moves live in code.
- `drafts.folder` is the UUIDv7 that names the draft's photo directory.
- A draft starts in `grouped` and moves to `titled` when Claude writes its title. It stays `titled` while it is described. `title_error` is the last failed title. Retry clears it.
- `drafts.sku`, `price`, and `condition` come from the note, and a person can edit them. `price` is above zero. `condition` is one of Nifty's values. Check constraints enforce both.
- `nifty_item_id` is the Nifty item, unique. `nifty_create_started_at` without it means a create got no answer. `nifty_error` is the last failed send, and `nifty_sent_at` is when the draft was sent.
- A draft's note is its photo with `has_note`, at the last `position`.
- `photos.position` is unique per draft. Deleting a draft deletes its photos.
- A photo without a draft is in the uploads inbox. `draft_id` and `position` are both null or both set.
- `photos.captured_at` is when a shared photo was taken, from its EXIF data. A time without an offset is read as UTC. It is null when the file has none.
- `photos.original_path` is relative to the photo folder: `inbox/<file>` or `drafts/<folder>/<file>`. The file is never changed, and a sent draft's is deleted after 7 days.
- Seeds fill each empty table from its file in `server/priv/repo/seeds/`. Seeds never overwrite.
- `photos.has_note` says whether the photo is a sticky note, and is null until Claude answers. `note_text`, `note_sku`, `note_price`, and `note_condition` are what the note says, each null when it doesn't. `classification_error` is the last failed classification. Retry clears it.
- `prompts.slug` is `classification`, `personalization`, `sticky_note`, or `title`. The app reads prompts by slug. The slug is set on create only.
- `canned_descriptions.personalize_prompt` follows the personalization prompt.
- `drafts.canned_description_id` holds Claude's choice or a person's change. Deleting the canned description sets it to null.
- `drafts.personalization` is Claude's sentences for the chosen description. A new description clears it.
- `drafts.description` is the canned body and the personalization, or a person's edit.
- `drafts.ebay_category_guess` and `poshmark_category_guess` are the category paths Claude expects.
- The category and shipping policy ids are Nifty's, beside their names. `listing_choices` holds what their dropdowns offer. `listing_attributes` holds the `edit_item` entries, and is null until filled. `listing_error` is the last failed pick, or what Nifty refused on a send.
- `drafts.description_error` is the last failed describe. Retry clears it.
- `drafts.personalization_error` is the last failed personalization. Retry clears it.

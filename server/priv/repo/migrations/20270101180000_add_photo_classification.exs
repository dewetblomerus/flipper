defmodule Flipper.Repo.Migrations.AddPhotoClassification do
  use Ecto.Migration

  def change do
    alter table(:photos) do
      add :has_note, :boolean
      add :note_text, :text
      add :note_sku, :text
      add :note_price, :decimal
      add :note_condition, :text
      add :classification_error, :text
    end

    # Seeds fill only an empty table. This adds the prompt to one that has rows.
    execute """
            INSERT INTO prompts (slug, body, inserted_at, updated_at)
            SELECT 'sticky_note', $prompt$You look at one photo from a second-hand seller's phone. It shows either an item for sale, or a sticky note the seller wrote about an item.

            has_note is true when the photo includes a note the seller wrote: a sticky note, card, or slip of paper with their writing. It counts whatever it says, such as a SKU, a price, a flaw, a missing part, a story, or a bin number, however much of the frame it fills, and whatever lies around or under it. The one exception is a card that gives only measurements: that is a photo of the item. Tags, labels, and packaging that belong to the item are not notes.

            note_text is all the text on the note, exactly as written.

            sku, price, and condition come from the note. Copy the SKU exactly. Give the price as a number without a currency sign. Use null for anything the note does not say. Never guess.$prompt$, now(), now()
            WHERE EXISTS (SELECT 1 FROM prompts)
            ON CONFLICT (slug) DO NOTHING
            """,
            "SELECT 1"

    # Queues the photos already in the inbox.
    execute """
            INSERT INTO oban_jobs (worker, queue, args, max_attempts, priority)
            SELECT 'Flipper.Workers.ClassifyPhoto', 'ai', jsonb_build_object('photo_id', id), 3, 1
            FROM photos WHERE draft_id IS NULL
            """,
            "SELECT 1"
  end
end

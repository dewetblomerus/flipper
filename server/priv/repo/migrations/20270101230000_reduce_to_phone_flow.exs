defmodule Flipper.Repo.Migrations.ReduceToPhoneFlow do
  use Ecto.Migration

  # One way: it deletes rows and columns.
  def up do
    # Their photo rows go with them.
    execute "DELETE FROM drafts WHERE folder IS NULL"

    execute """
    UPDATE oban_jobs SET state = 'cancelled', cancelled_at = timezone('UTC', now())
    WHERE state IN ('suspended', 'scheduled', 'available', 'executing', 'retryable')
      AND (worker = 'Flipper.Workers.EditPhoto'
        OR (args ? 'draft_id'
          AND NOT EXISTS (SELECT 1 FROM drafts WHERE id = (args->>'draft_id')::bigint)))
    """

    drop table(:draft_snapshots)
    drop constraint(:drafts, :drafts_source)

    alter table(:drafts) do
      remove :ebay_draft_id
      remove :listed_at
    end

    execute "UPDATE drafts SET state = 'sent' WHERE state = 'finished'"
    # A note can say $0. A person fills in the price.
    execute "UPDATE drafts SET price = NULL WHERE price <= 0"

    alter table(:drafts) do
      modify :folder, :string, null: false
      modify :state, :text, null: false
    end

    create constraint(:drafts, :drafts_state,
             check: "state IN ('grouped', 'titled', 'sending', 'sent')"
           )

    create constraint(:drafts, :drafts_condition,
             check: """
             condition IN ('NEW', 'LIKE_NEW', 'NEW_WITH_IMPERFECTIONS', 'EXCELLENT', 'GOOD', 'FAIR')
             """
           )

    create constraint(:drafts, :drafts_price, check: "price > 0")
    create unique_index(:drafts, [:nifty_item_id])

    drop constraint(:photos, :photos_subject_box)

    alter table(:photos) do
      remove :edited_path
      remove :edited_content_type
      remove :subject_left
      remove :subject_top
      remove :subject_width
      remove :subject_height
      remove :brightness_percent
      remove :rotation
      remove :use_edited
    end

    # Paths become relative to the photo folder, wherever that folder was.
    execute """
    UPDATE photos SET original_path =
      regexp_replace(original_path, '^.*/(inbox/[^/]+|drafts/[^/]+/[^/]+)$', '\\1')
    """
  end
end

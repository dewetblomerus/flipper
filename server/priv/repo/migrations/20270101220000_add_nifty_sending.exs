defmodule Flipper.Repo.Migrations.AddNiftySending do
  use Ecto.Migration

  def change do
    alter table(:drafts) do
      add :price, :decimal
      add :condition, :string
      add :nifty_item_id, :string
      add :nifty_error, :text
      add :nifty_create_started_at, :utc_datetime_usec
      add :nifty_sent_at, :utc_datetime_usec
    end

    # Phone drafts take their price and condition from their note.
    execute """
            UPDATE drafts d SET
              price = p.note_price,
              condition = CASE lower(trim(p.note_condition))
                WHEN 'new' THEN 'NEW'
                WHEN 'new with tags' THEN 'NEW'
                WHEN 'nwt' THEN 'NEW'
                WHEN 'like new' THEN 'LIKE_NEW'
                WHEN 'new without tags' THEN 'LIKE_NEW'
                WHEN 'nwot' THEN 'LIKE_NEW'
                WHEN 'new with imperfections' THEN 'NEW_WITH_IMPERFECTIONS'
                WHEN 'excellent' THEN 'EXCELLENT'
                WHEN 'good' THEN 'GOOD'
                WHEN 'fair' THEN 'FAIR'
              END
            FROM photos p
            WHERE p.draft_id = d.id AND p.has_note AND d.folder IS NOT NULL
            """,
            "SELECT 1"
  end
end

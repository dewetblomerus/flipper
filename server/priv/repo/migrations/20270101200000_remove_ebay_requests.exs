defmodule Flipper.Repo.Migrations.RemoveEbayRequests do
  use Ecto.Migration

  def change do
    execute """
            UPDATE drafts SET state = 'photo_edits_approved'
            WHERE state IN ('field_removals_drafted', 'field_removals_approved')
            """,
            "SELECT 1"

    execute """
            DELETE FROM oban_jobs
            WHERE queue = 'ebay_cookie_requests'
              OR worker = 'Flipper.Workers.RecordLostEbayWrites'
            """,
            "SELECT 1"

    alter table(:drafts) do
      remove :fetch_error, :text
      remove :import_read_at, :utc_datetime_usec
      remove :approved_removals, {:array, :text}
      remove :ebay_error, :text
    end

    alter table(:photos) do
      remove :edited_ebay_url, :string
      remove :replaced_on_ebay_at, :utc_datetime_usec
    end
  end
end

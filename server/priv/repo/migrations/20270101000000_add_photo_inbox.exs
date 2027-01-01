defmodule Flipper.Repo.Migrations.AddPhotoInbox do
  use Ecto.Migration

  def change do
    alter table(:photos) do
      modify :draft_id, :bigint, null: true, from: {:bigint, null: false}
      modify :position, :integer, null: true, from: {:integer, null: false}
      add :captured_at, :utc_datetime_usec
    end

    create constraint(:photos, :photos_draft_position,
             check: "(draft_id IS NULL) = (position IS NULL)"
           )
  end
end

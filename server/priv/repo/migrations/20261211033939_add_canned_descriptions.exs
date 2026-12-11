defmodule Flipper.Repo.Migrations.AddCannedDescriptions do
  use Ecto.Migration

  def change do
    create table(:canned_descriptions, primary_key: false) do
      add :id, :identity, primary_key: true
      add :title, :text, null: false
      add :body, :text, null: false
      add :personalize_prompt, :text

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:canned_descriptions, [:title])

    alter table(:drafts) do
      add :canned_description_id, references(:canned_descriptions, on_delete: :nilify_all)
      add :description, :text
      add :description_error, :text
    end

    create index(:drafts, [:canned_description_id])
  end
end

defmodule Flipper.Repo.Migrations.CreatePrompts do
  use Ecto.Migration

  def change do
    create table(:prompts, primary_key: false) do
      add :id, :identity, primary_key: true
      add :slug, :text, null: false
      add :body, :text, null: false

      timestamps(type: :utc_datetime_usec)
    end

    create unique_index(:prompts, [:slug])
  end
end

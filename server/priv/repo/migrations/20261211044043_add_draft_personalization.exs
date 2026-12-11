defmodule Flipper.Repo.Migrations.AddDraftPersonalization do
  use Ecto.Migration

  def change do
    alter table(:drafts) do
      add :personalization, :text
      add :personalization_error, :text
    end
  end
end

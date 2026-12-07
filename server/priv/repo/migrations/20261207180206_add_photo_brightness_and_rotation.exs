defmodule Flipper.Repo.Migrations.AddPhotoBrightnessAndRotation do
  use Ecto.Migration

  def change do
    alter table(:photos) do
      add :brightness_percent, :integer, null: false, default: 110
      add :rotation, :integer, null: false, default: 0
    end
  end
end

defmodule Flipper.Repo.Migrations.AddDraftCategories do
  use Ecto.Migration

  def up do
    alter table(:drafts) do
      add :ebay_category_guess, :string
      add :poshmark_category_guess, :string
    end

    execute """
    UPDATE oban_jobs SET worker = 'Flipper.Workers.DescribeDraft'
    WHERE worker = 'Flipper.Workers.ChooseDescription'
    """
  end

  def down do
    execute """
    UPDATE oban_jobs SET worker = 'Flipper.Workers.ChooseDescription'
    WHERE worker = 'Flipper.Workers.DescribeDraft'
    """

    alter table(:drafts) do
      remove :ebay_category_guess
      remove :poshmark_category_guess
    end
  end
end

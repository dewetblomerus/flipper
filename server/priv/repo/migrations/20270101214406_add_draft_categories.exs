defmodule Flipper.Repo.Migrations.AddDraftCategories do
  use Ecto.Migration

  @incomplete "('suspended', 'scheduled', 'available', 'executing', 'retryable')"

  def up do
    alter table(:drafts) do
      add :ebay_category_guess, :string
      add :poshmark_category_guess, :string
      add :ebay_category_id, :string
      add :ebay_category, :string
      add :poshmark_category_id, :string
      add :poshmark_category, :string
      add :shipping_policy_id, :string
      add :shipping_policy, :string
      add :listing_choices, :map
      add :listing_attributes, :map
      add :listing_error, :text
    end

    execute """
    UPDATE oban_jobs SET worker = 'Flipper.Workers.DescribeDraft'
    WHERE worker = 'Flipper.Workers.ChooseDescription'
    """

    # Drafts already titled get their category guesses.
    execute """
    INSERT INTO oban_jobs (worker, queue, args, max_attempts, state, scheduled_at)
    SELECT 'Flipper.Workers.DescribeDraft', 'ai', jsonb_build_object('draft_id', id), 3,
      'available', timezone('UTC', now())
    FROM drafts d
    WHERE d.state = 'titled' AND NOT EXISTS (
      SELECT 1 FROM oban_jobs j
      WHERE j.worker = 'Flipper.Workers.DescribeDraft' AND j.state IN #{@incomplete}
        AND (j.args->>'draft_id')::bigint = d.id)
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
      remove :ebay_category_id
      remove :ebay_category
      remove :poshmark_category_id
      remove :poshmark_category
      remove :shipping_policy_id
      remove :shipping_policy
      remove :listing_choices
      remove :listing_attributes
      remove :listing_error
    end
  end
end

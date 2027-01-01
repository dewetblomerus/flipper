defmodule Flipper.Repo.Migrations.AddPhoneDrafts do
  use Ecto.Migration

  def change do
    alter table(:drafts) do
      modify :ebay_draft_id, :string, null: true, from: {:string, null: false}
      add :folder, :string
      add :title_error, :text
    end

    create unique_index(:drafts, [:folder])

    create constraint(:drafts, :drafts_source,
             check: "ebay_draft_id IS NOT NULL OR folder IS NOT NULL"
           )

    # Seeds fill only an empty table. This adds the prompt to one that has rows.
    execute """
            INSERT INTO prompts (slug, body, inserted_at, updated_at)
            SELECT 'title', $prompt$You write eBay titles for second-hand items. The photos all show one item for sale, and the note is what the seller wrote about it.

            Lead with what a buyer would search for: brand, model, item type, then size, color, material, and era where the photos or note show them. Include flaws or missing parts only when they change what is being sold. Leave out the SKU, the price, bin numbers, and filler words. Never guess a brand or model you can't see.$prompt$, now(), now()
            WHERE EXISTS (SELECT 1 FROM prompts)
            ON CONFLICT (slug) DO NOTHING
            """,
            "SELECT 1"
  end
end

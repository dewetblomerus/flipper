defmodule Flipper.Repo.Migrations.DescribeTitledDrafts do
  use Ecto.Migration

  # Delayed, so a server still running during the deploy can't take the jobs and drop them.
  def change do
    execute """
            INSERT INTO oban_jobs (worker, queue, args, max_attempts, state, scheduled_at)
            SELECT 'Flipper.Workers.ChooseDescription', 'ai',
              jsonb_build_object('draft_id', id), 3, 'scheduled',
              timezone('UTC', now()) + interval '5 minutes'
            FROM drafts WHERE state = 'titled' AND canned_description_id IS NULL
            """,
            "SELECT 1"
  end
end

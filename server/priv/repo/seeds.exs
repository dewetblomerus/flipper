# Fills each empty table from its backup in priv/repo/seeds, which saves in the web UI
# rewrite. Tables with rows are left alone.
#
# In dev, `mix run` boots the app, and its boot import reads eBay. Run this without it:
#
#     mix run --no-start -e 'Application.ensure_all_started(:ecto_sql); Flipper.Repo.start_link(); Code.require_file("priv/repo/seeds.exs")'

alias Flipper.Repo
alias Flipper.Seeds

dir = Path.expand("seeds", __DIR__)
now = DateTime.utc_now()

for table <- Seeds.tables(), schema = Seeds.schema(table), not Repo.exists?(schema) do
  rows =
    for attrs <- Seeds.read(table, dir),
        do: Map.merge(attrs, %{inserted_at: now, updated_at: now})

  Repo.insert_all(schema, rows)
end

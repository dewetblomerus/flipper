# In dev, `mix run` boots the app, and its boot import reads eBay. Run this without it:
#
#     mix run --no-start -e 'Application.ensure_all_started(:ecto_sql); Flipper.Repo.start_link(); Code.require_file("priv/repo/seeds.exs")'

Flipper.Seeds.fill()

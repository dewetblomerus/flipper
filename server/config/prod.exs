import Config

# `mix assets.deploy` builds this manifest of digested static files.
config :flipper, FlipperWeb.Endpoint, cache_static_manifest: "priv/static/cache_manifest.json"

config :logger, level: :info

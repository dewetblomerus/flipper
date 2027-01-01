import Config

# `mix assets.deploy` builds this manifest of digested static files.
config :flipper, FlipperWeb.Endpoint, cache_static_manifest: "priv/static/cache_manifest.json"

# Redirect HTTP to HTTPS behind a TLS proxy. Read at compile time.
config :flipper, FlipperWeb.Endpoint,
  force_ssl: [
    rewrite_on: [:x_forwarded_proto],
    exclude: [hosts: ["localhost", "127.0.0.1"]]
  ]

config :logger, level: :info

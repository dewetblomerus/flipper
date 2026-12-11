# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :flipper,
  ecto_repos: [Flipper.Repo],
  generators: [timestamp_type: :utc_datetime],
  photo_dir: Path.expand("../uploads", __DIR__),
  photo_editor: Flipper.Photos.GroundingDino,
  photo_edit_python: "python3"

config :flipper, Oban,
  repo: Flipper.Repo,
  # Every eBay cookie request runs in ebay_cookie_requests. The cooldown jitters its job
  # starts, at least 5s apart. Photo edits never reach eBay, so photos has no cooldown.
  queues: [
    ebay_cookie_requests: [limit: 1, dispatch_cooldown: :timer.seconds(10)],
    photos: 2,
    ai: 1,
    upkeep: 1
  ],
  cron: [
    crontab: [
      {"@hourly", Flipper.Workers.ImportDrafts},
      {"* * * * *", Flipper.Workers.RecordLostEbayWrites}
    ]
  ],
  pruner: [max_age: {7, :days}],
  # Every worker times out sooner, so an older executing job was cut off by a shutdown.
  lifeline: [rescue_after: {6, :minutes}]

# Configure the endpoint
config :flipper, FlipperWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: FlipperWeb.ErrorHTML, json: FlipperWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Flipper.PubSub,
  live_view: [signing_salt: "qyNf3jXe"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :flipper, Flipper.Mailer, adapter: Swoosh.Adapters.Local

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  flipper: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.3",
  flipper: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Keep secrets out of logged params.
config :phoenix, :filter_parameters, ["password", "ebay_cookie"]

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"

import Config

# Configure your database
config :flipper, Flipper.Repo,
  username: "postgres",
  password: "postgres",
  hostname: "localhost",
  database: "flipper_dev",
  stacktrace: true,
  show_sensitive_data_on_connection_error: true,
  pool_size: 10

# For development, we disable any cache and enable
# debugging and code reloading.
#
# The watchers configuration can be used to run external
# watchers to your application. For example, we can use it
# to bundle .js and .css sources.
config :flipper, FlipperWeb.Endpoint,
  # Bind all IPv4 interfaces so LAN machines can connect.
  http: [ip: {0, 0, 0, 0}],
  check_origin: false,
  code_reloader: true,
  debug_errors: true,
  secret_key_base: "OGgu0KgavJMMlsB6nYaeY/PQDI2hrFYtWNCF4VEgpJEMECt9jrvrs9DV56ql3ZYS",
  watchers: [
    esbuild: {Esbuild, :install_and_run, [:flipper, ~w(--sourcemap=inline --watch)]},
    tailwind: {Tailwind, :install_and_run, [:flipper, ~w(--watch)]}
  ]

# Do not include metadata nor timestamps in development logs
config :logger, :default_formatter, format: "[$level] $message\n"

# Also log to log/dev.log, with timestamps, for reading outside the terminal.
config :flipper, :logger, [
  {:handler, :file_log, :logger_std_h,
   %{
     config: %{
       file: ~c"#{Path.expand("../log/dev.log", __DIR__)}",
       max_no_bytes: 10_000_000,
       max_no_files: 5
     },
     formatter:
       Logger.Formatter.new(format: "$date $time [$level] $message\n", colors: [enabled: false])
   }}
]

# Set a higher stacktrace during development. Avoid configuring such
# in production as building large stacktraces may be expensive.
config :phoenix, :stacktrace_depth, 20

# Initialize plugs at runtime for faster development compilation
config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  # Include debug annotations and locations in rendered markup.
  # Changing this configuration will require mix clean and a full recompile.
  debug_heex_annotations: true,
  debug_attributes: true,
  # Enable helpful, but potentially expensive runtime checks
  enable_expensive_runtime_checks: true

# Saves in the web UI back up to seed files under git.
config :flipper, seeds_dir: Path.expand("../priv/repo/seeds", __DIR__)

import Config

if System.get_env("PHX_SERVER") do
  config :flipper, FlipperWeb.Endpoint, server: true
end

config :flipper, FlipperWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

# Test hard-codes fake values in config/test.exs.
if config_env() == :dev do
  # One cookie file for every worktree.
  config :flipper,
         :ebay_cookie_path,
         Path.join(System.user_home() || "/", "code/flipper/ebay_cookie")
end

if config_env() != :test do
  # "false" stops the drafts list import at start and hourly.
  config :flipper, :import_drafts, System.get_env("IMPORT_DRAFTS") != "false"

  # The browser extension's token. Unset, the server refuses every extension request.
  config :flipper, :extension_token, System.get_env("EXTENSION_TOKEN")

  config :flipper, :pushover,
    token: System.fetch_env!("PUSHOVER_TOKEN"),
    user: System.fetch_env!("PUSHOVER_USER")

  config :flipper, :anthropic,
    api_key:
      System.get_env("ANTHROPIC_API_KEY") ||
        raise("""
        ANTHROPIC_API_KEY is not set. Flipper uses it to choose and personalize descriptions.
        Set it in the environment (in dev, mise.local.toml), then start the server again.
        Get a key at https://console.anthropic.com/settings/keys
        """)
end

if config_env() == :dev do
  # Reload browser tabs when matching files change.
  config :flipper, FlipperWeb.Endpoint,
    live_reload: [
      web_console_logger: true,
      patterns: [
        # Static assets, except user uploads
        ~r"priv/static/(?!uploads/).*\.(js|css|png|jpeg|jpg|gif|svg)$"E,
        # Router, Controllers, LiveViews and LiveComponents
        ~r"lib/flipper_web/router\.ex$"E,
        ~r"lib/flipper_web/(controllers|live|components)/.*\.(ex|heex)$"E
      ]
    ]
end

if config_env() == :prod do
  required = fn name ->
    case System.get_env(name) do
      value when value in [nil, ""] -> raise "environment variable #{name} is missing"
      value -> value
    end
  end

  config :flipper, Flipper.Repo,
    url: required.("DATABASE_URL"),
    pool_size: String.to_integer(System.get_env("POOL_SIZE", "10"))

  config :flipper, FlipperWeb.Endpoint,
    url: [host: required.("PHX_HOST"), port: 443, scheme: "https"],
    http: [ip: {0, 0, 0, 0, 0, 0, 0, 0}],
    secret_key_base: required.("SECRET_KEY_BASE")

  config :flipper,
    seeds_dir: required.("SEEDS_DIR"),
    photo_dir: required.("PHOTO_DIR"),
    ebay_cookie_path: required.("EBAY_COOKIE_PATH")
end

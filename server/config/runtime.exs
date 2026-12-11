import Config

config :flipper, FlipperWeb.Endpoint,
  http: [port: String.to_integer(System.get_env("PORT", "4000"))]

# Test hard-codes fake values in config/test.exs.
if config_env() != :test do
  # One cookie file for every worktree.
  config :flipper,
         :ebay_cookie_path,
         Path.join(System.user_home() || "/", "code/flipper/ebay_cookie")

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
        Add it to mise.local.toml (see mise.local.toml.example), then start the server again.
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

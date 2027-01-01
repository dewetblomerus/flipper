defmodule Flipper.ReleaseConfigTest do
  # Sets environment variables.
  use ExUnit.Case, async: false

  alias Flipper.Workers.ImportDrafts

  @required ~w(DATABASE_URL SECRET_KEY_BASE PHX_HOST SEEDS_DIR PHOTO_DIR EBAY_COOKIE_PATH)
  @names @required ++ ~w(PUSHOVER_TOKEN PUSHOVER_USER ANTHROPIC_API_KEY)

  setup do
    before = Map.new(@names, &{&1, System.get_env(&1)})
    on_exit(fn -> System.put_env(before) end)
    Enum.each(@names, &System.put_env(&1, "x"))
  end

  test "a missing required variable is named" do
    for name <- @required do
      System.delete_env(name)

      assert_raise RuntimeError, "environment variable #{name} is missing", fn ->
        Config.Reader.read!("config/runtime.exs", env: :prod)
      end

      System.put_env(name, "x")
    end
  end

  test "the hourly import is left out while imports are off" do
    refute List.keymember?(Flipper.Application.oban_config()[:cron][:crontab], ImportDrafts, 1)
  end
end

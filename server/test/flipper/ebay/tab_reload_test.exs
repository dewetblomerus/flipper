defmodule Flipper.Ebay.TabReloadTest do
  use ExUnit.Case, async: false

  alias Flipper.Ebay.Session
  alias Flipper.Ebay.TabReload

  setup do
    path = Application.fetch_env!(:flipper, :ebay_cookie_path)
    marker = path <> ".reloaded"
    previous = Application.get_env(:flipper, :ebay_cookie)
    Application.put_env(:flipper, :ebay_cookie, nil)
    for file <- [path, marker], do: File.rm(file)

    on_exit(fn ->
      for file <- [path, marker], do: File.rm(file)
      Application.put_env(:flipper, :ebay_cookie, previous)
    end)

    %{marker: marker}
  end

  test "never reloads while the cookie is accepted" do
    :ok = Session.set("secret-value")

    refute TabReload.claim()
  end

  test "reloads once while a cookie is needed, then waits 5 minutes", %{marker: marker} do
    assert TabReload.claim()
    refute TabReload.claim()

    File.touch!(marker, System.os_time(:second) - 299)
    refute TabReload.claim()

    File.touch!(marker, System.os_time(:second) - 300)
    assert TabReload.claim()
  end

  test "reloads for a rejected cookie" do
    :ok = Session.set("secret-value")
    :ok = Session.reject("secret-value", 429, "eBay returned 429")

    assert TabReload.claim()
  end
end

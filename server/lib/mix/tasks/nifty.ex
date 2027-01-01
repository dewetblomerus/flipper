defmodule Mix.Tasks.Nifty do
  @shortdoc "Tests Nifty's MCP server: login, check, tools, call"
  @moduledoc """
  Tests Nifty's MCP server without starting Flipper.

      mix nifty login                # sign in through a browser
      mix nifty check                # read call with the saved sign-in
      mix nifty tools                # save every tool's input schema
      mix nifty call TOOL [ARGS.json]

  `call` refuses every tool that can change a marketplace listing. See docs/nifty.md.
  """
  use Mix.Task

  alias Flipper.Nifty.{Mcp, OAuth, Store}

  # Reads, and writes that stay inside Nifty. Publishing tools are left out.
  @allowed ~w(create_draft_item edit_item get_account_settings get_action_status
              get_category_attributes get_inventory_item get_item_images get_pending_edits
              get_photo_upload_url load_dynamic_attributes search_attribute_members
              search_categories search_inventory)
  @check_tool "get_account_settings"

  @impl Mix.Task
  def run(args) do
    Mix.Task.run("app.config")
    {:ok, _} = Application.ensure_all_started(:req)

    case command(args) do
      :ok -> :ok
      {:error, error} -> Mix.raise(text(error))
    end
  end

  @doc false
  def command(["login"]), do: login()
  def command(["check"]), do: check()
  def command(["tools"]), do: tools()
  def command(["call", name]), do: call(name, %{})

  def command(["call", name, file]) do
    with {:ok, json} <- File.read(file),
         {:ok, %{} = arguments} <- Jason.decode(json) do
      call(name, arguments)
    else
      _ -> {:error, "#{file} isn't a readable JSON object"}
    end
  end

  def command(_args),
    do: {:error, "Usage: mix nifty login | check | tools | call TOOL [ARGS.json]"}

  defp login do
    {:ok, _} = Application.ensure_all_started(:bandit)

    {:ok, server} =
      Bandit.start_link(
        plug: {Flipper.Nifty.Callback, self()},
        ip: {127, 0, 0, 1},
        port: 0,
        startup_log: false
      )

    {:ok, {_ip, port}} = ThousandIsland.listener_info(server)

    with {:ok, pending} <- OAuth.start("http://127.0.0.1:#{port}/callback") do
      Mix.shell().info(
        "Nifty registered this client. Open this URL on this machine:\n\n#{pending.url}\n"
      )

      receive do
        {:callback, params} -> signed_in(OAuth.finish(pending, params))
      after
        :timer.minutes(10) -> {:error, "No sign-in within 10 minutes"}
      end
    end
  end

  defp signed_in({:ok, session}) do
    Store.log("#{timestamp()} login scope=#{session["scope"]}")
    Mix.shell().info("Signed in. Scope: #{session["scope"]}. Saved in #{Store.dir()}.")

    if !session["refresh_token"],
      do: Mix.shell().error("Nifty sent no refresh token, so this sign-in will expire.")

    :ok
  end

  defp signed_in(error), do: error

  defp check do
    result =
      with {:ok, session, token} <- OAuth.session(),
           {:ok, client} <- Mcp.connect(session["access_token"]),
           {:ok, _} <- Mcp.call_tool(client, @check_tool, %{}) do
        days = div(System.os_time(:second) - session["signed_in_at"], 86_400)
        {:ok, "ok, #{days} days after sign-in, access token #{token}"}
      end

    {status, message} = result
    message = text(message)
    line = "#{timestamp()} check #{if status == :ok, do: message, else: "failed: " <> message}"
    Store.log(line)

    if status == :ok, do: Mix.shell().info(line), else: {:error, message}
  end

  defp tools do
    with {:ok, client} <- connect(),
         {:ok, tools} <- Mcp.list_tools(client) do
      Store.write("tools.json", Jason.encode!(tools, pretty: true))
      Enum.each(tools, &Mix.shell().info(&1["name"]))
      Mix.shell().info("Schemas saved in #{Store.path("tools.json")}.")
    end
  end

  defp call(name, arguments) when name in @allowed do
    with {:ok, client} <- connect(),
         {:ok, result} <- Mcp.call_tool(client, name, arguments) do
      Mix.shell().info(Jason.encode!(result, pretty: true))
    end
  end

  defp call(name, _arguments), do: {:error, "#{name} isn't allowed in this test"}

  defp connect do
    with {:ok, session, _} <- OAuth.session() do
      Mcp.connect(session["access_token"])
    end
  end

  defp text({:refused, message}), do: message
  defp text(message), do: message

  defp timestamp, do: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
end

defmodule Flipper.Application do
  @moduledoc false

  use Application

  alias Flipper.Workers.ImportDrafts

  @impl true
  def start(_type, _args) do
    Logger.add_handlers(:flipper)

    children = [
      FlipperWeb.Telemetry,
      Flipper.Repo,
      {Phoenix.PubSub, name: Flipper.PubSub},
      Flipper.Ebay.Session,
      {Flipper.Ebay.CookieAlert, Application.fetch_env!(:flipper, :pushover)},
      {Oban, oban_config()},
      # Imports the drafts list at boot, which also rejects a stale cookie.
      {Task, &queue_boot_import/0},
      FlipperWeb.Endpoint
    ]

    opts = [strategy: :one_for_one, name: Flipper.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    FlipperWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  @doc """
  The Oban config, without the hourly drafts import while `:import_drafts` is off.
  """
  def oban_config do
    config = Application.fetch_env!(:flipper, Oban)

    if import_drafts?() do
      config
    else
      update_in(config[:cron][:crontab], &List.keydelete(&1, ImportDrafts, 1))
    end
  end

  defp import_drafts?, do: Application.get_env(:flipper, :import_drafts, true)

  defp queue_boot_import do
    if import_drafts?() do
      Oban.insert!(ImportDrafts.new(%{}))
    end
  end
end

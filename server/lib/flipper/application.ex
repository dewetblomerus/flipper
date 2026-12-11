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
      {Oban, Application.fetch_env!(:flipper, Oban)},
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

  defp queue_boot_import do
    if Application.get_env(:flipper, :import_at_boot, true) do
      Oban.insert!(ImportDrafts.new(%{}))
    end
  end
end

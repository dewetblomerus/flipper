defmodule Flipper.Application do
  @moduledoc false

  use Application

  alias Flipper.Logs.Jobs

  @impl true
  def start(_type, _args) do
    Logger.add_handlers(:flipper)
    Jobs.attach()

    children = [
      FlipperWeb.Telemetry,
      Flipper.Repo,
      {Phoenix.PubSub, name: Flipper.PubSub},
      {Oban, Application.fetch_env!(:flipper, Oban)},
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
end

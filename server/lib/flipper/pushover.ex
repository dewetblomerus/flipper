defmodule Flipper.Pushover do
  @moduledoc """
  Sends a normal-priority Pushover notification.
  """

  @url "https://api.pushover.net/1/messages.json"

  @doc """
  Options: `:token` and `:user` (required), `:req_options`.
  """
  def notify(title, message, opts) do
    params = [
      token: Keyword.fetch!(opts, :token),
      user: Keyword.fetch!(opts, :user),
      title: title,
      message: message,
      priority: 0
    ]

    req_opts =
      Keyword.merge(
        [method: :post, url: @url, form: params, retry: :transient, max_retries: 3],
        Keyword.get(opts, :req_options, [])
      )

    case Req.request(req_opts) do
      {:ok, %{status: 200}} -> :ok
      {:ok, %{status: status}} -> {:error, "Pushover returned #{status}"}
      {:error, exception} -> {:error, Exception.message(exception)}
    end
  end
end

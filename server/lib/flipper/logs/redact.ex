defmodule Flipper.Logs.Redact do
  @moduledoc """
  Removes secrets from text bound for a log: the values Flipper holds, and anything
  shaped like a credential.
  """

  alias Flipper.Nifty.Store

  @filtered "[FILTERED]"

  # Names whose value is secret.
  @names "access_token|refresh_token|id_token|client_secret|code_verifier|verifier|token|api_key|" <>
           "secret_key_base|password|authorization|bearer|x-api-key|cookie|set-cookie|" <>
           "mcp-session-id|_flipper_key|_csrf_token|(?<!_)code|uploadUrl"

  @doc "Returns `text` with each secret replaced."
  def redact(text) do
    known = Enum.reduce(known(), text, &String.replace(&2, &1, @filtered))

    Enum.reduce(patterns(), known, fn {pattern, replacement}, text ->
      Regex.replace(pattern, text, replacement)
    end)
  end

  defp patterns do
    [
      # "name" => "value", name: "value", {"name", "value"}, {:name, "value"}
      {Regex.compile!(
         ~s/((?<![A-Za-z0-9])(?:#{@names})\\\\*"?\\s*(?:=>|:|=|,)\\s*\\[?(?:~c|<<)?\\\\*")[^"\\\\]+/,
         "i"
       ), "\\1#{@filtered}"},
      # A Cookie header line
      {~r/((?:set-)?cookie:\s*)(?=[\w-]+=)[^"\r\n]+/i, "\\1#{@filtered}"},
      # name=value in a query, a form, or a cookie
      {Regex.compile!(~s/((?<![A-Za-z0-9])(?:#{@names})=)[^&\\s"';,\\\\]+/, "i"),
       "\\1#{@filtered}"},
      {~r/(Bearer\s+)[A-Za-z0-9._~+\/=-]+/i, "\\1#{@filtered}"},
      {~r/sk-ant-[A-Za-z0-9_-]+/, @filtered},
      # A password in a URL
      {~r/(:\/\/[^\/\s:@"]*:)[^\/\s@"]+@/, "\\1#{@filtered}@"},
      # A signed upload address
      {~r/((?:X-Amz-[A-Za-z-]+|Signature|sig)=)[^&\s"]+/i, "\\1#{@filtered}"}
    ]
  end

  # Short values would blank ordinary words.
  defp known do
    (env() ++ config() ++ nifty())
    |> Enum.filter(&(is_binary(&1) and byte_size(&1) >= 6))
    |> Enum.uniq()
    # A longer secret may hold a shorter one.
    |> Enum.sort_by(&byte_size/1, :desc)
  end

  defp env do
    for {name, value} <- System.get_env(),
        name =~ ~r/TOKEN|SECRET|PASSWORD|COOKIE|API_KEY|PUSHOVER_USER/,
        do: value
  end

  defp config do
    anthropic = Application.get_env(:flipper, :anthropic, [])
    pushover = Application.get_env(:flipper, :pushover, [])
    endpoint = Application.get_env(:flipper, FlipperWeb.Endpoint, [])

    [anthropic[:api_key], pushover[:token], pushover[:user], endpoint[:secret_key_base]]
  end

  # The patterns still apply to a sign-in that can't be read.
  defp nifty do
    case Store.read_session() do
      {:ok, session} -> [session["access_token"], session["refresh_token"]]
      {:error, _reason} -> []
    end
  rescue
    Jason.DecodeError -> []
  end
end

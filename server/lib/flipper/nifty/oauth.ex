defmodule Flipper.Nifty.OAuth do
  @moduledoc """
  Signs in to Nifty's MCP server: client registration, authorization code with PKCE, and
  token refresh. The endpoints come from Nifty's `/.well-known` metadata.
  """

  alias Flipper.Nifty.Store

  @issuer "https://api.nifty.ai/api/auth"
  @resource "https://api.nifty.ai/api/mcp"
  @scope "mcp:read offline_access"

  @doc "Registers a client and returns the sign-in URL with what `finish/2` needs."
  def start(redirect_uri) do
    registration = %{
      client_name: "Flipper",
      redirect_uris: [redirect_uri],
      grant_types: ["authorization_code", "refresh_token"],
      response_types: ["code"],
      token_endpoint_auth_method: "none",
      scope: @scope
    }

    with {:ok, %{"client_id" => client_id}} <- post("/oauth2/register", json: registration) do
      verifier = random()
      state = random()

      query =
        URI.encode_query(
          response_type: "code",
          client_id: client_id,
          redirect_uri: redirect_uri,
          scope: @scope,
          state: state,
          code_challenge: Base.url_encode64(:crypto.hash(:sha256, verifier), padding: false),
          code_challenge_method: "S256",
          resource: @resource
        )

      {:ok,
       %{
         url: "#{@issuer}/oauth2/authorize?#{query}",
         client_id: client_id,
         redirect_uri: redirect_uri,
         verifier: verifier,
         state: state
       }}
    end
  end

  @doc "Trades the callback's code for tokens and saves them."
  def finish(%{state: state} = pending, %{"state" => state, "code" => code}) do
    form = [
      grant_type: "authorization_code",
      code: code,
      redirect_uri: pending.redirect_uri,
      client_id: pending.client_id,
      code_verifier: pending.verifier,
      resource: @resource
    ]

    with {:ok, tokens} <- post("/oauth2/token", form: form) do
      save(%{"client_id" => pending.client_id, "signed_in_at" => now()}, tokens)
    end
  end

  def finish(%{state: state}, %{"state" => state} = params) do
    {:error, "Nifty refused the sign-in: #{params["error"]} #{params["error_description"]}"}
  end

  def finish(_pending, _params), do: {:error, "The callback's state didn't match"}

  @doc """
  Runs `fun` while no other process here reads or writes the sign-in, so a rotating refresh
  token is used once.
  """
  def locked(fun), do: :global.trans({__MODULE__, self()}, fun, [node()])

  @doc """
  Returns `{:ok, session, :reused | :refreshed}` with a usable access token, saving any
  tokens Nifty rotates. `{:error, {:refused, message}}` means only a new sign-in helps.
  """
  def session do
    with {:ok, session} <- Store.read_session() do
      if session["expires_at"] > now() + 60,
        do: {:ok, session, :reused},
        else: refresh(session)
    end
  end

  defp refresh(%{"refresh_token" => token} = session) when is_binary(token) do
    form = [
      grant_type: "refresh_token",
      refresh_token: token,
      client_id: session["client_id"],
      resource: @resource
    ]

    with {:ok, tokens} <- post("/oauth2/token", form: form),
         {:ok, session} <- save(session, tokens) do
      {:ok, session, :refreshed}
    end
  end

  defp refresh(_session),
    do: {:error, {:refused, "The access token expired and there is no refresh token"}}

  defp save(session, %{"access_token" => access} = tokens) do
    session =
      Map.merge(session, %{
        "access_token" => access,
        "refresh_token" => tokens["refresh_token"] || session["refresh_token"],
        "expires_at" => now() + (tokens["expires_in"] || 0),
        "scope" => tokens["scope"]
      })

    Store.write_session(session)
    {:ok, session}
  end

  defp save(_session, _tokens), do: {:error, "Nifty sent no access token"}

  defp post(path, opts) do
    opts =
      [url: @issuer <> path, retry: false, redirect: false]
      |> Keyword.merge(opts)
      |> Keyword.merge(Application.get_env(:flipper, :nifty_req_options, []))

    case Req.post(opts) do
      {:ok, %{status: status, body: %{} = body}} when status in [200, 201] ->
        {:ok, body}

      {:ok, %{status: status, body: body}} ->
        message = "Nifty returned #{status} from #{path}#{reason(body)}"

        if status in [400, 401] and opts[:form][:grant_type] == "refresh_token",
          do: {:error, {:refused, message}},
          else: {:error, message}

      {:error, exception} ->
        {:error, "Nifty request failed: #{Exception.message(exception)}"}
    end
  end

  # Only the error fields: a body can hold tokens.
  defp reason(%{"error" => error} = body), do: ": #{error} #{body["error_description"]}"
  defp reason(_body), do: ""

  defp random, do: Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
  defp now, do: System.os_time(:second)
end

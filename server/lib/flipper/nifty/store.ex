defmodule Flipper.Nifty.Store do
  @moduledoc """
  Keeps the Nifty sign-in and test results in private files outside the repo.
  """

  def dir do
    Application.get_env(:flipper, :nifty_dir) || Path.expand("~/.config/flipper/nifty")
  end

  def path(name), do: Path.join(dir(), name)

  def read_session do
    case File.read(path("session.json")) do
      {:ok, json} -> {:ok, Jason.decode!(json)}
      {:error, :enoent} -> {:error, "Not signed in. Run `mix nifty login`."}
      {:error, reason} -> {:error, "Session unreadable: #{:file.format_error(reason)}"}
    end
  end

  def write_session(session), do: write("session.json", Jason.encode!(session))

  @doc "Replaces a file in one step, readable by its owner only."
  def write(name, contents) do
    File.mkdir_p!(dir())
    File.chmod!(dir(), 0o700)
    temp = path(name <> ".tmp")
    File.touch!(temp)
    File.chmod!(temp, 0o600)
    File.write!(temp, contents)
    File.rename!(temp, path(name))
  end

  def log(line) do
    File.mkdir_p!(dir())
    File.write!(path("checks.log"), line <> "\n", [:append])
  end
end

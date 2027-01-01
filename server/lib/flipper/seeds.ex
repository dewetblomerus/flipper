defmodule Flipper.Seeds do
  @moduledoc """
  Backs up what people edit in the web UI as seed files, one JSON file per table in
  `:seeds_dir`. Text is stored as an array of lines, so diffs show changed lines.
  `fill/0` reads them back.
  """

  import Ecto.Query

  alias Flipper.Descriptions.CannedDescription
  alias Flipper.Prompts.Prompt
  alias Flipper.Repo

  # table => {schema, fields (the first sorts), multi-line fields}
  @tables %{
    prompts: {Prompt, [:slug, :body], [:body]},
    canned_descriptions:
      {CannedDescription, [:title, :body, :personalize_prompt], [:body, :personalize_prompt]}
  }

  @doc """
  Fills each empty table from its file in `:seeds_dir`, or else from the one shipped in
  `priv/repo/seeds`. Tables with rows are left alone.
  """
  def fill do
    now = DateTime.utc_now()

    for {table, {schema, _fields, _lines}} <- @tables, not Repo.exists?(schema) do
      rows =
        for attrs <- read(table, source(table)),
            do: Map.merge(attrs, %{inserted_at: now, updated_at: now})

      Repo.insert_all(schema, rows)
    end

    :ok
  end

  @doc """
  Rewrites the table's file after a successful save. Returns the result unchanged.
  """
  def written({:ok, _record} = result, table) do
    write(table)
    result
  end

  def written(result, _table), do: result

  @doc """
  Rewrites the table's whole file from the database. Does nothing without `:seeds_dir`.
  """
  def write(table) do
    case Application.get_env(:flipper, :seeds_dir) do
      nil -> :ok
      dir -> write(table, dir)
    end
  end

  def write(table, dir) do
    {schema, [key | _] = fields, lines} = @tables[table]

    records =
      for record <- Repo.all(from r in schema, order_by: field(r, ^key)) do
        Jason.OrderedObject.new(
          for field <- fields, do: {field, encode(Map.fetch!(record, field), field in lines)}
        )
      end

    File.mkdir_p!(dir)
    File.write!(path(dir, table), Jason.encode!(records, pretty: true) <> "\n")
  end

  @doc """
  The table's records as attribute maps, or `[]` when it has no file.
  """
  def read(table, dir) do
    {_schema, fields, _lines} = @tables[table]

    case File.read(path(dir, table)) do
      {:ok, json} ->
        json |> Jason.decode!() |> Enum.map(&attrs(&1, fields))

      {:error, :enoent} ->
        []
    end
  end

  def unix_newlines(text) when is_binary(text), do: String.replace(text, "\r\n", "\n")
  def unix_newlines(nil), do: nil

  defp source(table) do
    saved = Application.get_env(:flipper, :seeds_dir)

    if saved && File.exists?(path(saved, table)),
      do: saved,
      else: Application.app_dir(:flipper, "priv/repo/seeds")
  end

  defp attrs(record, fields) do
    Map.new(fields, fn field -> {field, decode(record[to_string(field)])} end)
  end

  defp encode(text, true) when is_binary(text), do: String.split(text, "\n")
  defp encode(value, _lines?), do: value

  defp decode(lines) when is_list(lines), do: Enum.join(lines, "\n")
  defp decode(value), do: value

  defp path(dir, table), do: Path.join(dir, "#{table}.json")
end

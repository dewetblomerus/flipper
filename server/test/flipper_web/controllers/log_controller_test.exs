defmodule FlipperWeb.LogControllerTest do
  # Adds a logger handler, and sets application env.
  use FlipperWeb.ConnCase, async: false

  require Logger

  alias Flipper.LogFile

  defp messages(conn) do
    conn.resp_body
    |> String.split("\n", trim: true)
    |> Enum.map(&Jason.decode!(&1)["message"])
  end

  defp write(dir, name, lines) do
    File.mkdir_p!(dir)
    File.write!(Path.join(dir, name), Enum.map(lines, &[Jason.encode!(&1), ?\n]))
  end

  defp line(message, level \\ "info", ago \\ 0) do
    time = DateTime.utc_now() |> DateTime.add(-ago, :minute) |> DateTime.to_iso8601()
    %{time: time, level: level, message: message}
  end

  test "serves what is logged as JSON lines", %{conn: conn} do
    LogFile.start()
    Logger.error("the lamp broke", request_id: "req-1")
    LogFile.flush()

    conn = get(conn, ~p"/logs")

    assert ["application/x-ndjson" <> _] = get_resp_header(conn, "content-type")

    assert %{"level" => "error", "message" => "the lamp broke", "request_id" => "req-1"} =
             conn.resp_body |> String.trim() |> Jason.decode!()
  end

  test "reads the rotated files, oldest first", %{conn: conn} do
    dir = LogFile.start()
    write(dir, "flipper.log.1", [line("first")])
    write(dir, "flipper.log.0", [line("second")])
    write(dir, "flipper.log", [line("third")])

    assert messages(get(conn, ~p"/logs")) == ~w(first second third)
  end

  test "level keeps that level and above", %{conn: conn} do
    dir = LogFile.start()
    write(dir, "flipper.log", Enum.map(~w(info warning error critical), &line(&1, &1)))

    assert messages(get(conn, ~p"/logs?level=error")) == ~w(error critical)
  end

  test "since takes minutes, hours, or days", %{conn: conn} do
    dir = LogFile.start()

    write(dir, "flipper.log", [
      line("week", "info", 7 * 24 * 60),
      line("hours", "info", 120),
      line("now")
    ])

    assert messages(get(conn, ~p"/logs?since=30m")) == ~w(now)
    assert messages(get(conn, ~p"/logs?since=3h")) == ~w(hours now)
    assert messages(get(conn, ~p"/logs?since=8d")) == ~w(week hours now)
  end

  test "limit keeps the newest, 500 by default", %{conn: conn} do
    dir = LogFile.start()
    write(dir, "flipper.log", Enum.map(1..501, &line("#{&1}")))

    assert messages(get(conn, ~p"/logs?limit=2")) == ~w(500 501)
    assert ["2" | _] = served = messages(get(conn, ~p"/logs"))
    assert length(served) == 500
  end

  test "a bad parameter is refused", %{conn: conn} do
    for query <- ~w(level=loud since=1w since[]=1h limit=0 limit=ten) do
      assert conn |> get("/logs?#{query}") |> response(400), query
    end
  end

  test "is empty where no log file is written", %{conn: conn} do
    assert conn |> get(~p"/logs") |> response(200) == ""
  end

  test "the files stay under the size cap", %{conn: conn} do
    dir = LogFile.start(max_no_bytes: 1_000)
    for n <- 1..200, do: Logger.error("line #{n}")
    LogFile.flush()

    sizes = dir |> File.ls!() |> Enum.map(&File.stat!(Path.join(dir, &1)).size)
    assert length(sizes) <= 5
    # A file rotates after the line that fills it.
    assert Enum.all?(sizes, &(&1 < 1_200))
    assert List.last(messages(get(conn, ~p"/logs"))) == "line 200"

    {:handler, _id, _module, %{config: prod}} = Flipper.Logs.handler(dir)
    assert prod.max_no_bytes * (prod.max_no_files + 1) <= 50_000_000
  end
end

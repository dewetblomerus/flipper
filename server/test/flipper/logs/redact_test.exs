defmodule Flipper.Logs.RedactTest do
  use ExUnit.Case, async: true

  alias Flipper.Logs.Redact

  test "credentials are removed in the shapes they are logged in" do
    shapes = [
      ~s(%{"access_token" => "s3cr3t"}),
      ~s(%{token: "s3cr3t", session_id: nil}),
      ~s({"refresh_token":"s3cr3t"}),
      ~s(body: "{\\"access_token\\":\\"s3cr3t\\"}"),
      ~s({"cookie", "_flipper_key=s3cr3t"}),
      ~s([{"x-api-key", "s3cr3t"}]),
      ~s(auth: {:bearer, "s3cr3t"}),
      ~s(authorization: Bearer s3cr3t),
      ~s(GET /nifty/callback?code=s3cr3t&state=x),
      ~s(token=s3cr3t&user=x),
      ~s(https://upload.test/1?X-Amz-Signature=s3cr3t),
      ~s(ecto://postgres:s3cr3t@postgres/flipper),
      ~s(key sk-ant-s3cr3t),
      ~s(%{"x-api-key" => ["s3cr3t"]}),
      ~s(%{verifier: "s3cr3t", state: "x"}),
      ~s(cookie: session=s3cr3t; theme=dark)
    ]

    for shape <- shapes do
      refute Redact.redact(shape) =~ "s3cr3t", shape
    end
  end

  test "the keys Flipper holds are removed wherever they are" do
    refute Redact.redact("it said test-key and test-token") =~ "test-"
  end

  test "ordinary text stays" do
    text = ~s(Nifty error -32000: no category for draft_id 7, status code: 404, pg_code: "42P01")
    assert Redact.redact(text) == text
  end
end

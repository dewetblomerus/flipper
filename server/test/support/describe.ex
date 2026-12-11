defmodule Flipper.Describe do
  @moduledoc """
  Gives a draft a canned description and Claude's personalization, as the AI jobs would.
  """

  alias Flipper.Descriptions

  @body "A test description."
  @personalization "A test personalization."

  def body, do: @body
  def personalization, do: @personalization
  def description, do: @body <> "\n\n" <> @personalization

  def describe(draft) do
    {:ok, canned} =
      Descriptions.create_canned(%{title: "Test #{System.unique_integer()}", body: @body})

    {:ok, _draft} = Descriptions.pick(draft, canned.id)
    personalize(draft, canned.id)
    draft
  end

  def personalize(draft, canned_id) do
    Req.Test.stub(Flipper.Ai, fn conn ->
      text = Jason.encode!(%{personalization: @personalization})

      Req.Test.json(conn, %{
        "stop_reason" => "end_turn",
        "content" => [%{"type" => "text", "text" => text}]
      })
    end)

    :ok = Descriptions.personalize(draft.id, canned_id)
  end
end

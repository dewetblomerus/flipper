defmodule Flipper.Describe do
  @moduledoc """
  Gives a draft a canned description, as the choice job would.
  """

  alias Flipper.Descriptions

  @body "A test description."

  def body, do: @body

  def describe(draft) do
    {:ok, canned} =
      Descriptions.create_canned(%{title: "Test #{System.unique_integer()}", body: @body})

    {:ok, _draft} = Descriptions.pick(draft, canned.id)
    draft
  end
end

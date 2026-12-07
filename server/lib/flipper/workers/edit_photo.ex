defmodule Flipper.Workers.EditPhoto do
  @moduledoc """
  Crops the first photo and moves the draft when that edit is saved.
  """

  use Oban.Worker,
    queue: :photos,
    # Each shutdown mid-edit uses an attempt.
    max_attempts: 10,
    unique: [
      period: :infinity,
      states: :incomplete,
      keys: [:photo_id]
    ]

  alias Flipper.Drafts

  @impl true
  def timeout(_job), do: :timer.minutes(5)

  @impl true
  def perform(%Oban.Job{args: %{"photo_id" => id}}) do
    Drafts.edit_photo(Drafts.get_photo!(id))
  end
end

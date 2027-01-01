defmodule Flipper.Fixtures do
  @moduledoc """
  Drafts ready for photo work.
  """

  alias Flipper.Descriptions
  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Drafts.Snapshot
  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Repo
  alias Flipper.Workers.EditPhoto

  @jpeg <<0xFF, 0xD8, 0xFF, 0xD9>>

  @doc """
  A draft in `photos_taken` with `count` photos, its first edit and description queued.
  """
  def photo_draft(count \\ 1, title \\ "Vintage lamp") do
    draft =
      Repo.insert!(%Draft{
        ebay_draft_id: to_string(System.unique_integer([:positive])),
        title: title,
        state: "photos_taken"
      })

    dir = Photos.draft_dir(draft)
    File.mkdir_p!(dir)

    [first | _] =
      for position <- 1..count do
        path = Path.join(dir, "#{position}.jpg")
        File.write!(path, @jpeg)

        Repo.insert!(%Photo{
          draft_id: draft.id,
          position: position,
          original_path: path,
          original_content_type: "image/jpeg"
        })
      end

    Repo.insert!(%Snapshot{draft_id: draft.id, modules: %{}})
    Oban.insert!(EditPhoto.new(%{photo_id: first.id}))
    {:ok, _job} = Descriptions.enqueue(draft)
    Drafts.get_draft!(draft.id)
  end
end

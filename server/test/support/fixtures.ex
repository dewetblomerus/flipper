defmodule Flipper.Fixtures do
  @moduledoc """
  Drafts with their photo files.
  """

  alias Flipper.Drafts.Draft
  alias Flipper.Photos
  alias Flipper.Photos.Photo
  alias Flipper.Repo

  @doc """
  A titled draft with one item photo and its note. `fields` override the draft's.
  """
  def draft(fields \\ []) do
    draft =
      %Draft{state: "titled", title: "Vintage lamp", folder: Ecto.UUID.generate(version: 7)}
      |> struct!(fields)
      |> Repo.insert!()

    photo(draft, 1, has_note: false)
    photo(draft, 2, has_note: true)
    draft
  end

  @doc """
  A draft's photo, with a file that holds `jpeg-<position>`.
  """
  def photo(draft, position, fields \\ []) do
    relative = Path.join(Photos.draft_path(draft), "#{position}.jpg")
    file = Photos.path(relative)
    File.mkdir_p!(Path.dirname(file))
    File.write!(file, "jpeg-#{position}")

    %Photo{
      draft_id: draft.id,
      position: position,
      original_path: relative,
      original_content_type: "image/jpeg"
    }
    |> struct!(fields)
    |> Repo.insert!()
  end
end

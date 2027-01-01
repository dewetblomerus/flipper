defmodule Flipper.SeedsTest do
  # Sets the app-wide seeds directory.
  use Flipper.DataCase, async: false

  alias Flipper.Descriptions
  alias Flipper.Prompts
  alias Flipper.Seeds

  @moduletag :tmp_dir

  setup %{tmp_dir: dir} do
    Application.put_env(:flipper, :seeds_dir, dir)
    on_exit(fn -> Application.delete_env(:flipper, :seeds_dir) end)
  end

  test "saves rewrite the seed files, which read back as saved", %{tmp_dir: dir} do
    {:ok, towels} =
      Descriptions.create_canned(%{
        title: "Towels",
        body: "Soft.\r\n\r\nVintage.",
        personalize_prompt: "Name the colors."
      })

    {:ok, _new} = Descriptions.create_canned(%{title: "New!", body: "Unused."})

    assert Seeds.read(:canned_descriptions, dir) == [
             %{title: "New!", body: "Unused.", personalize_prompt: nil},
             %{title: "Towels", body: "Soft.\n\nVintage.", personalize_prompt: "Name the colors."}
           ]

    assert File.read!(Path.join(dir, "canned_descriptions.json")) =~
             ~s("body": [\n      "Soft.",\n      "",\n      "Vintage."\n    ])

    {:ok, _towels} = Descriptions.delete_canned(towels)
    assert [%{title: "New!"}] = Seeds.read(:canned_descriptions, dir)

    [classification | _] = Prompts.list()
    {:ok, _prompt} = Prompts.update(classification, %{body: "Choose well."})

    assert Seeds.read(:prompts, dir) == [
             %{slug: "classification", body: "Choose well."},
             %{slug: "personalization", body: "The personalization prompt."},
             %{slug: "sticky_note", body: "The sticky_note prompt."},
             %{slug: "title", body: "The title prompt."}
           ]
  end

  test "fills only empty tables, from saved files before shipped ones", %{tmp_dir: dir} do
    File.write!(Path.join(dir, "canned_descriptions.json"), ~s([{"title": "Saved", "body": "B"}]))
    prompts = Prompts.list()

    assert :ok = Seeds.fill()

    assert [%{title: "Saved"}] = Descriptions.list_canned()
    assert Prompts.list() == prompts
  end

  test "a table without a file reads as empty", %{tmp_dir: dir} do
    assert Seeds.read(:prompts, dir) == []
  end
end

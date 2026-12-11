# Adds the canned descriptions to an empty table. Run with `mix run priv/repo/seeds.exs`.
# A person edits them on /descriptions, so seeds never overwrite.

alias Flipper.Descriptions

if Descriptions.list_canned() == [] do
  for attrs <- [
        %{
          title: "Cosmetics",
          body: "Placeholder: the cosmetics description.",
          personalize_prompt: "Placeholder: how to personalize a cosmetics description."
        },
        %{
          title: "Vintage towels",
          body: "Placeholder: the vintage towels description.",
          personalize_prompt:
            "Placeholder: the search keywords for vintage towels, and how to choose them from the photo."
        },
        %{
          title: "New item",
          body: "Placeholder: the description for a new item.",
          personalize_prompt: "Placeholder: how to personalize a new item's description."
        }
      ] do
    {:ok, _canned} = Descriptions.create_canned(attrs)
  end
end

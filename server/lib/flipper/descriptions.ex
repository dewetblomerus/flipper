defmodule Flipper.Descriptions do
  @moduledoc """
  Canned descriptions, the one each draft is given (by Claude, or by a person), and Claude's
  personalization of it.
  """

  import Ecto.Query

  alias Flipper.Ai
  alias Flipper.Descriptions.CannedDescription
  alias Flipper.Descriptions.Facts
  alias Flipper.Drafts
  alias Flipper.Drafts.Draft
  alias Flipper.Listings
  alias Flipper.Photos
  alias Flipper.Prompts
  alias Flipper.Repo
  alias Flipper.Seeds
  alias Flipper.Workers.DescribeDraft
  alias Flipper.Workers.PersonalizeDescription

  # Nifty's limit on a description's length.
  @max_length 1500

  # Ends every personalization prompt, so no prompt has to carry it.
  @personalize_rules "Write in plain text, with no HTML, markdown, or emoji."

  @own_heading "Product Category Information, use only what can apply to this specific product"

  @category_rules "Give the eBay and Poshmark category paths that fit the item best, from " <>
                    "the top of each tree to the most specific category, such as " <>
                    "Women > Clothing > Dresses > Maxi Dresses."

  @answer_rules "Answer `title` with the chosen description's title, and " <>
                  "`personalization` with the sentences to follow its body, using its " <>
                  "Product Category Information."

  def list_canned, do: Repo.all(from c in CannedDescription, order_by: c.title)

  def get_canned!(id), do: Repo.get!(CannedDescription, id)

  def create_canned(attrs) do
    %CannedDescription{}
    |> CannedDescription.changeset(attrs)
    |> Repo.insert()
    |> Seeds.written(:canned_descriptions)
  end

  def update_canned(%CannedDescription{} = canned, attrs) do
    canned
    |> CannedDescription.changeset(attrs)
    |> Repo.update()
    |> Seeds.written(:canned_descriptions)
  end

  def delete_canned(%CannedDescription{} = canned) do
    canned
    |> Repo.delete()
    |> Seeds.written(:canned_descriptions)
  end

  def change_canned(%CannedDescription{} = canned, attrs \\ %{}) do
    CannedDescription.changeset(canned, attrs)
  end

  @doc """
  Builds the draft's description: the canned body, then Claude's personalization. Only this
  function joins them.
  """
  def compose(%Draft{personalization: text, canned_description: %CannedDescription{body: body}})
      when is_binary(text),
      do: body <> "\n\n" <> text

  def compose(%Draft{canned_description: %CannedDescription{body: body}}), do: body

  @doc """
  Queues Claude's description of the draft.
  """
  def enqueue(%Draft{id: id}), do: Oban.insert(DescribeDraft.new(%{draft_id: id}))

  @doc """
  Asks Claude, in one call, to choose the draft's canned description, personalize it, and
  guess its categories. A person's pick stays.
  """
  def describe(draft_id) do
    draft = Repo.get!(Draft, draft_id)

    if chosen?(draft) and guessed?(draft) do
      :ok
    else
      with {:ok, choosing} <- Prompts.body("classification"),
           {:ok, personalizing} <- Prompts.body("personalization"),
           {:ok, path, type} <- first_photo(draft_id),
           {:ok, canned} <- canned_by_title(),
           facts = Facts.draft(draft),
           system = describe_prompt(choosing, personalizing, facts),
           facts = facts ++ [{"Canned descriptions", menu(canned)}],
           {:ok, answer} <- Ai.describe(system, facts, {path, type}, Map.keys(canned)) do
        save_answer(draft_id, canned[answer["title"]], answer)
      end
    end
  end

  @doc """
  Asks Claude to personalize the canned description. A result for a description the draft no
  longer has is dropped. The description must fit Nifty's limit.
  """
  def personalize(draft_id, canned_id) do
    draft = Draft |> Repo.get!(draft_id) |> Repo.preload(:canned_description)

    if due?(draft, canned_id) do
      canned = draft.canned_description
      facts = Facts.draft(draft) ++ [{"Canned description", canned.body}]

      with :ok <- fits(draft),
           {:ok, prompt} <- Prompts.body("personalization"),
           {:ok, path, type} <- first_photo(draft_id),
           {:ok, text} <-
             Ai.personalize(personalize_prompt(prompt, canned, facts), facts, {path, type}),
           :ok <- fits(%{draft | personalization: text}) do
        save_personalization(draft_id, canned, text)
      end
    else
      :ok
    end
  end

  @doc """
  Saves a person's pick of canned description, until the draft is sent, and personalizes it.
  """
  def pick(%Draft{id: id}, canned_id) do
    result =
      Repo.transaction(fn ->
        with %Draft{state: "titled"} = draft <- lock(id),
             %CannedDescription{} = canned <- Repo.get(CannedDescription, canned_id),
             {:ok, draft} <- set_canned(draft, canned.id) do
          draft
        else
          {:error, reason} -> Repo.rollback(reason)
          _ -> Repo.rollback(:invalid_transition)
        end
      end)

    with {:ok, draft} <- result do
      Drafts.broadcast_changed(id)
      {:ok, draft}
    end
  end

  def record_error(draft_id, reason) when is_binary(reason) do
    {1, _} =
      Repo.update_all(from(d in Draft, where: d.id == ^draft_id),
        set: [description_error: reason]
      )

    Drafts.broadcast_changed(draft_id)
    :ok
  end

  def record_personalization_error(draft_id, canned_id, reason) when is_binary(reason) do
    Repo.update_all(
      from(d in Draft, where: d.id == ^draft_id and d.canned_description_id == ^canned_id),
      set: [personalization_error: reason]
    )

    Drafts.broadcast_changed(draft_id)
    :ok
  end

  @doc """
  Clears the failed choice or personalization, and asks Claude again.
  """
  def retry(%Draft{id: id}) do
    result =
      Repo.transaction(fn ->
        with %Draft{state: "titled"} = draft <- lock(id),
             {:ok, changes, job} <- retry_step(draft),
             {:ok, draft} <- change_draft(draft, changes),
             {:ok, %Oban.Job{conflict?: false}} <- Oban.insert(job) do
          draft
        else
          {:ok, %Oban.Job{conflict?: true}} -> Repo.rollback(:job_already_queued)
          {:error, reason} -> Repo.rollback(reason)
          _ -> Repo.rollback(:nothing_to_retry)
        end
      end)

    with {:ok, draft} <- result do
      Drafts.broadcast_changed(id)
      {:ok, draft}
    end
  end

  # What a changed canned description drops.
  defp cleared do
    [
      canned_description_id: nil,
      description_error: nil,
      personalization: nil,
      personalization_error: nil,
      description: nil
    ]
  end

  defp retry_step(%Draft{description_error: error} = draft) when is_binary(error) do
    {:ok, [description_error: nil], DescribeDraft.new(%{draft_id: draft.id})}
  end

  defp retry_step(%Draft{personalization_error: error, canned_description_id: canned_id} = draft)
       when is_binary(error) and not is_nil(canned_id) do
    {:ok, [personalization_error: nil], personalize_job(draft.id, canned_id)}
  end

  defp retry_step(_draft), do: :nothing_to_retry

  defp save_answer(draft_id, canned, answer) do
    {:ok, saved?} =
      Repo.transaction(fn ->
        case lock(draft_id) do
          %Draft{state: "titled"} = draft ->
            guesses = [
              ebay_category_guess: answer["ebay_category"],
              poshmark_category_guess: answer["poshmark_category"]
            ]

            {:ok, _draft} = change_draft(draft, guesses ++ choice(draft, canned, answer))
            {:ok, _job} = Listings.enqueue(draft.id)
            true

          _draft ->
            false
        end
      end)

    if saved?, do: Drafts.broadcast_changed(draft_id)
    :ok
  end

  defp choice(draft, canned, %{"personalization" => text}) do
    if chosen?(draft) do
      []
    else
      described = %{draft | personalization: text, canned_description: canned}
      changes = Keyword.put(cleared(), :canned_description_id, canned.id)

      case fits(described) do
        :ok ->
          Keyword.merge(changes, personalization: text, description: compose(described))

        {:error, reason} ->
          Keyword.put(changes, :personalization_error, reason)
      end
    end
  end

  # A new description needs its own personalization.
  defp set_canned(draft, canned_id) do
    changes = Keyword.put(cleared(), :canned_description_id, canned_id)

    with {:ok, draft} <- change_draft(draft, changes),
         {:ok, _job} <- Oban.insert(personalize_job(draft.id, canned_id)) do
      {:ok, draft}
    end
  end

  defp save_personalization(draft_id, %CannedDescription{id: canned_id} = canned, text) do
    {:ok, saved?} =
      Repo.transaction(fn ->
        draft = lock(draft_id)

        if draft.state == "titled" and due?(draft, canned_id) do
          described = %{draft | personalization: text, canned_description: canned}
          changes = [personalization: text, personalization_error: nil]
          {:ok, _draft} = change_draft(draft, [description: compose(described)] ++ changes)
          true
        else
          false
        end
      end)

    if saved?, do: Drafts.broadcast_changed(draft_id)

    :ok
  end

  defp fits(draft) do
    case String.length(compose(draft)) do
      length when length <= @max_length ->
        :ok

      length ->
        {:error, "the description is #{length} characters, over the limit of #{@max_length}"}
    end
  end

  defp personalize_job(draft_id, canned_id) do
    PersonalizeDescription.new(%{draft_id: draft_id, canned_description_id: canned_id})
  end

  defp personalize_prompt(prompt, %CannedDescription{personalize_prompt: own}, facts) do
    sections([
      {"Overall Goal & Directions", prompt},
      {@own_heading, own},
      {"System Rules", with_note_rule(@personalize_rules, facts)}
    ])
  end

  defp with_note_rule(prompt, facts) do
    [prompt, Facts.note_rule(facts)] |> Enum.reject(&is_nil/1) |> Enum.join("\n\n")
  end

  defp describe_prompt(choosing, personalizing, facts) do
    sections([
      {"Choosing the Description", choosing},
      {"Overall Goal & Directions", personalizing},
      {"Categories", @category_rules},
      {"System Rules", with_note_rule(@answer_rules <> " " <> @personalize_rules, facts)}
    ])
  end

  defp menu(canned) do
    canned
    |> Enum.sort_by(&elem(&1, 0))
    |> Enum.map_join(fn {title, %CannedDescription{body: body, personalize_prompt: own}} ->
      extra = if own in [nil, ""], do: "", else: "\n\n### #{@own_heading}\n#{own}"
      "\n\n## #{title}\n#{body}#{extra}"
    end)
  end

  defp sections(sections) do
    sections
    |> Enum.reject(fn {_heading, body} -> body in [nil, ""] end)
    |> Enum.map_join("\n\n", fn {heading, body} -> "# #{heading}\n#{body}" end)
  end

  defp guessed?(%Draft{ebay_category_guess: guess}), do: not is_nil(guess)

  defp chosen?(%Draft{canned_description_id: id}), do: not is_nil(id)

  defp due?(%Draft{canned_description_id: id, personalization: nil}, id), do: true
  defp due?(_draft, _canned_id), do: false

  defp first_photo(draft_id) do
    photo = Photos.first_photo(draft_id)

    case photo && Photos.photo_file(photo) do
      {:ok, path, type} -> {:ok, path, type}
      _ -> {:error, "the first photo is missing"}
    end
  end

  defp canned_by_title do
    case list_canned() do
      [] -> {:error, "there are no canned descriptions"}
      canned -> {:ok, Map.new(canned, &{&1.title, &1})}
    end
  end

  defp lock(id), do: Repo.one!(from d in Draft, where: d.id == ^id, lock: "FOR UPDATE")

  defp change_draft(draft, changes) do
    draft
    |> Ecto.Changeset.change(changes)
    |> Repo.update()
  end
end

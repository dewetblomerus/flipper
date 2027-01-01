defmodule FlipperWeb.DraftLive.Description do
  @moduledoc """
  A draft's description on its page: the canned choice, its progress and errors, and the
  text.
  """

  use FlipperWeb, :html

  alias Flipper.Descriptions

  attr :draft, Flipper.Drafts.Draft, required: true
  attr :form, Phoenix.HTML.Form, required: true
  attr :canned, :list, required: true
  attr :locked, :boolean, default: false

  def section(assigns) do
    ~H"""
    <section
      id="description"
      class="mt-8 space-y-3 rounded-xl border border-base-300 p-4"
    >
      <h2 class="text-lg font-semibold">Description</h2>
      <.form
        :if={not @locked}
        for={@form}
        id="description-form"
        phx-change="pick_description"
      >
        <.input
          field={@form[:canned_description_id]}
          type="select"
          label="Canned description"
          prompt="Choose a description"
          options={Enum.map(@canned, &{&1.title, &1.id})}
        />
      </.form>
      <p
        :if={description_status(@draft)}
        id="description-status"
        class="flex items-center gap-2 text-sm"
      >
        <.icon name="hero-arrow-path" class="size-4 motion-safe:animate-spin" />
        {description_status(@draft)}
      </p>
      <div :if={description_error(@draft)} class="flex items-center gap-4">
        <p id="description-error" class="text-sm">{description_error(@draft)}</p>
        <.button id="retry-description" phx-click="retry_description">Retry</.button>
      </div>
      <p :if={description(@draft)} id="description-body" class="whitespace-pre-line text-sm">
        {description(@draft)}
      </p>
    </section>
    """
  end

  # The saved text, or what would be saved.
  defp description(%{description: text}) when is_binary(text), do: text
  defp description(%{canned_description: %{}} = draft), do: Descriptions.compose(draft)
  defp description(_draft), do: nil

  defp description_status(%{description: text}) when is_binary(text), do: nil
  defp description_status(%{description_error: error}) when is_binary(error), do: nil
  defp description_status(%{canned_description_id: nil}), do: "Choosing description"
  defp description_status(%{personalization_error: error}) when is_binary(error), do: nil
  defp description_status(%{personalization: nil}), do: "Personalizing"
  defp description_status(_draft), do: nil

  defp description_error(%{description_error: error}) when is_binary(error),
    do: "Choosing a description failed: #{error}"

  defp description_error(%{personalization_error: error}) when is_binary(error),
    do: "Personalizing failed: #{error}"

  defp description_error(_draft), do: nil
end

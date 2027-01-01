defmodule FlipperWeb.PromptLive.Index do
  use FlipperWeb, :live_view

  alias Flipper.Prompts

  @impl true
  def render(assigns) do
    ~H"""
    <Layouts.app flash={@flash}>
      <.header>Prompts</.header>

      <.table id="prompts" rows={@streams.prompts}>
        <:col :let={{_id, prompt}} label="Slug">{prompt.slug}</:col>
        <:col :let={{_id, prompt}} label="Description">{Prompts.description(prompt.slug)}</:col>
        <:col :let={{_id, prompt}} label="Body">
          <span class="line-clamp-2">{prompt.body}</span>
        </:col>
        <:action :let={{_id, prompt}}>
          <.link navigate={~p"/prompts/#{prompt}/edit"}>Edit</.link>
        </:action>
      </.table>
    </Layouts.app>
    """
  end

  @impl true
  def mount(_params, _session, socket) do
    {:ok,
     socket
     |> assign(:page_title, "Prompts")
     |> stream(:prompts, Prompts.list())}
  end
end

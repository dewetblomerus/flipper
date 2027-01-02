defmodule FlipperWeb.Router do
  use FlipperWeb, :router

  import Oban.Web.Router
  import Phoenix.LiveDashboard.Router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {FlipperWeb.Layouts, :root}
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  # A share from Android carries no CSRF token. ShareController refuses other sites.
  pipeline :share do
    plug :accepts, ["html"]
  end

  # Agents fetch it with no session and any Accept header.
  scope "/", FlipperWeb do
    get "/logs", LogController, :index
  end

  scope "/", FlipperWeb do
    pipe_through :share

    post "/share", ShareController, :create
  end

  scope "/", FlipperWeb do
    pipe_through :browser

    get "/share", ShareController, :show
    post "/nifty/connect", NiftyController, :connect
    get "/nifty/callback", NiftyController, :callback
    get "/photos/:id/original", PhotoController, :original

    # Its own session, so moving to or from `/` reloads the root layout.
    live_session :auto, on_mount: FlipperWeb.RequirePrompts do
      live "/", AutoLive
    end

    live_session :default, on_mount: FlipperWeb.RequirePrompts do
      live "/drafts", DraftLive.Index, :index
      live "/drafts/:id", DraftLive.Show, :show

      live "/photos", PhotoLive.Index, :index
      live "/photos/:id", PhotoLive.Show, :show

      live "/descriptions", DescriptionLive.Index, :index
      live "/descriptions/new", DescriptionLive.Form, :new
      live "/descriptions/:id/edit", DescriptionLive.Form, :edit
    end

    live "/nifty", NiftyLive

    live "/prompts", PromptLive.Index, :index
    live "/prompts/new", PromptLive.Form, :new
    live "/prompts/:id/edit", PromptLive.Form, :edit
  end

  scope "/" do
    pipe_through :browser

    oban_dashboard("/oban", logo_path: "/")
    live_dashboard "/dashboard", metrics: FlipperWeb.Telemetry
  end
end

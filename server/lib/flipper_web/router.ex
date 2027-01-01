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

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", FlipperWeb do
    pipe_through :share

    post "/share", ShareController, :create
  end

  scope "/", FlipperWeb do
    pipe_through :browser

    get "/share", ShareController, :show
    get "/photos/:id/edited", PhotoController, :edited
    get "/photos/:id", PhotoController, :show

    # Its own session, so moving to or from `/` reloads the root layout.
    live_session :auto, on_mount: FlipperWeb.RequirePrompts do
      live "/", AutoLive
    end

    live_session :default, on_mount: FlipperWeb.RequirePrompts do
      live "/drafts", DraftLive.Index, :index
      live "/drafts/new", DraftLive.Form, :new
      live "/drafts/:id", DraftLive.Show, :show

      live "/photos", PhotoLive.Index, :index

      live "/descriptions", DescriptionLive.Index, :index
      live "/descriptions/new", DescriptionLive.Form, :new
      live "/descriptions/:id/edit", DescriptionLive.Form, :edit
    end

    live "/prompts", PromptLive.Index, :index
    live "/prompts/new", PromptLive.Form, :new
    live "/prompts/:id/edit", PromptLive.Form, :edit
  end

  scope "/" do
    pipe_through :browser

    oban_dashboard("/oban", logo_path: "/")
    live_dashboard "/dashboard", metrics: FlipperWeb.Telemetry
  end

  scope "/api", FlipperWeb do
    pipe_through :api

    post "/ebay_cookie", EbayCookieController, :create
    # The extension asks every second, so it stays out of the log.
    post "/ebay_cookie/reload", EbayCookieController, :reload, log: false
  end
end

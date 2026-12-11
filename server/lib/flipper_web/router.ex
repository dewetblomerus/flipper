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

  pipeline :api do
    plug :accepts, ["json"]
  end

  scope "/", FlipperWeb do
    pipe_through :browser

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

  # Enable LiveDashboard and Swoosh mailbox preview in development
  if Application.compile_env(:flipper, :dev_routes) do
    # If you want to use the LiveDashboard in production, you should put
    # it behind authentication and allow only admins to access it.
    # If your application does not have an admins-only section yet,
    # you can use Plug.BasicAuth to set up some basic authentication
    # as long as you are also using SSL (which you should anyway).

    scope "/dev" do
      pipe_through :browser

      forward "/mailbox", Plug.Swoosh.MailboxPreview
    end
  end
end

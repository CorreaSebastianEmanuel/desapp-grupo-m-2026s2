defmodule FootballMarketWeb.Router do
  use FootballMarketWeb, :router

  pipeline :browser do
    plug :accepts, ["html"]
    plug :fetch_session
    plug :fetch_live_flash
    plug :put_root_layout, html: {FootballMarketWeb.Layouts, :root}
    plug FootballMarketWeb.Plugs.BrowserOrigin
    plug :protect_from_forgery
    plug :put_secure_browser_headers
  end

  pipeline :api_public do
    plug :accepts, ["json"]
  end

  pipeline :metrics_scrape do
    plug :accepts, ["text"]
    plug FootballMarketWeb.Plugs.MetricsAuth
  end

  pipeline :api_protected do
    plug :accepts, ["json"]
    plug FootballMarketWeb.Plugs.AuthenticateAPI
  end

  scope "/", FootballMarketWeb do
    pipe_through :browser

    get "/", PageController, :home
    get "/docs", ApiDocsController, :index
  end

  scope "/", FootballMarketWeb do
    pipe_through :metrics_scrape

    get "/metrics", MetricsController, :index, metadata: %{authentication_policy: :metrics_token}
  end

  scope "/", FootballMarketWeb do
    pipe_through :api_public

    get "/health/live", HealthController, :live, metadata: %{authentication_policy: :api_public}

    get "/health/ready", HealthController, :ready, metadata: %{authentication_policy: :api_public}

    get "/health/info", HealthController, :info, metadata: %{authentication_policy: :api_public}
  end

  scope "/", FootballMarketWeb do
    pipe_through :browser
    get "/sign-in", SessionController, :new
    post "/sign-in", SessionController, :create
    get "/register", SessionController, :new_registration
    post "/register", SessionController, :create_registration
    post "/sign-out", SessionController, :delete
  end

  pipeline :workspace do
    plug FootballMarketWeb.Plugs.BrowserAuth
  end

  pipeline :administrator do
    plug FootballMarketWeb.Plugs.BrowserAuth, :administrator
  end

  scope "/", FootballMarketWeb do
    pipe_through [:browser, :workspace, :administrator]

    live_session :administrator,
      session: {FootballMarketWeb.Plugs.BrowserAuth, :live_session, []},
      on_mount: [
        {FootballMarketWeb.Live.BrowserAuth, :workspace},
        {FootballMarketWeb.Live.BrowserAuth, :administrator}
      ] do
      live "/administration", AdministrationLive, :index
      live "/administration/business-metrics", BusinessMetricsLive, :index

      if Application.compile_env(:football_market, :local_admin_enabled, false) do
        live "/__local/ops", LocalAdminLive, :index
      end
    end
  end

  scope "/", FootballMarketWeb do
    pipe_through [:browser, :workspace]

    live_session :workspace,
      session: {FootballMarketWeb.Plugs.BrowserAuth, :live_session, []},
      on_mount: [{FootballMarketWeb.Live.BrowserAuth, :workspace}] do
      live "/portfolio", WorkspaceLive, :portfolio
      live "/transactions", WorkspaceLive, :transactions
      live "/ranking", WorkspaceLive, :ranking
      live "/players", WorkspaceLive, :players
      live "/conditional-orders", WorkspaceLive, :conditional_orders
      live "/administration/audit-logs", AuditLogsLive, :index
    end
  end

  scope "/api", FootballMarketWeb do
    pipe_through :api_protected

    get "/business-metrics", BusinessMetricsController, :index,
      metadata: %{authentication_policy: :api_protected}

    post "/conditional-orders", ConditionalOrderController, :create,
      metadata: %{authentication_policy: :api_protected}

    get "/conditional-orders", ConditionalOrderController, :index,
      metadata: %{authentication_policy: :api_protected}

    post "/conditional-orders/:id/cancel", ConditionalOrderController, :cancel,
      metadata: %{authentication_policy: :api_protected}

    get "/conditional-orders/:id", ConditionalOrderController, :show,
      metadata: %{authentication_policy: :api_protected}

    get "/portfolio/allocation", PortfolioController, :allocation,
      metadata: %{authentication_policy: :api_protected}

    get "/portfolio/history", PortfolioController, :history,
      metadata: %{authentication_policy: :api_protected}

    get "/ranking", RankingController, :index, metadata: %{authentication_policy: :api_protected}

    get "/transactions", TransactionController, :index,
      metadata: %{authentication_policy: :api_protected}

    post "/purchases", PurchaseController, :create,
      metadata: %{authentication_policy: :api_protected}

    post "/sales", SaleController, :create, metadata: %{authentication_policy: :api_protected}

    get "/players", PlayerController, :index, metadata: %{authentication_policy: :api_protected}

    get "/players/:player_id/quotes/current", QuoteController, :current,
      metadata: %{authentication_policy: :api_protected}

    get "/players/:player_id/quotes/history", QuoteController, :history,
      metadata: %{authentication_policy: :api_protected}

    get "/players/:player_id/quotes/at", QuoteController, :at,
      metadata: %{authentication_policy: :api_protected}

    get "/players/:player_id", PlayerController, :show,
      metadata: %{authentication_policy: :api_protected}
  end
end

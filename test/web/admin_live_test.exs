defmodule FootballMarketWeb.AdminLiveTest do
  use FootballMarketWeb.ConnCase, async: false
  @moduletag :integration

  alias FootballMarket.{Catalog, Repo}
  alias FootballMarket.Workers.{CatalogSync, QuoteClose}

  test "restricts /administration to administrators and allows switching valuation strategies" do
    admin = create_admin!()
    investor = create_user!()
    _fixture = create_catalog_fixture!()

    # Non-admin investor receives 403
    forbidden = build_conn() |> with_browser_session(investor) |> get("/administration")
    assert forbidden.status == 403

    # Admin inspects and activates a preset strategy
    admin_conn = build_conn() |> with_browser_session(admin)
    {:ok, view, html} = live(admin_conn, "/administration")
    assert html =~ "Estrategias del mercado"
    assert html =~ "General"
    assert html =~ "Por posición"

    [first_version | _] = :sys.get_state(view.pid).socket.assigns.versions
    updated_html = render_click(view, "activate", %{"version_id" => first_version.id})
    assert updated_html =~ "Estrategia activa actualizada"
    assert updated_html =~ "Activa"
  end

  test "administrators enqueue configured operations once and inspect their job statuses" do
    previous_token = System.get_env("FOOTBALL_DATA_ORG_TOKEN")

    on_exit(fn ->
      if previous_token,
        do: System.put_env("FOOTBALL_DATA_ORG_TOKEN", previous_token),
        else: System.delete_env("FOOTBALL_DATA_ORG_TOKEN")
    end)

    System.delete_env("FOOTBALL_DATA_ORG_TOKEN")
    admin = create_admin!()
    fixture = create_catalog_fixture!()
    conn = build_conn() |> with_browser_session(admin)
    {:ok, view, _html} = live(conn, "/administration")

    assert has_element?(view, "#administration-jobs-empty")
    assert has_element?(view, ~s(button[phx-click="sync_catalog"][disabled]))
    assert has_element?(view, ~s(button[phx-click="recalculate_quotes"][disabled]))
    assert render_click(view, "sync_catalog", %{}) =~ "Configurá el proveedor"
    assert render_click(view, "recalculate_quotes", %{}) =~ "Seleccioná una estrategia"
    assert Oban.Testing.all_enqueued(repo: Repo, worker: CatalogSync) == []
    assert Oban.Testing.all_enqueued(repo: Repo, worker: QuoteClose) == []

    System.put_env("FOOTBALL_DATA_ORG_TOKEN", "test-admin-catalog-token")
    create_active_strategy_and_mapping!(fixture.positions)
    {:ok, view, _html} = live(conn, "/administration")

    sync_button = element(view, ~s(button[phx-click="sync_catalog"]))
    assert render_click(sync_button) =~ "Sincronización solicitada para 5 de las cinco ligas"
    assert render_click(sync_button) =~ "Sincronización solicitada para 5 de las cinco ligas"
    jobs = Oban.Testing.all_enqueued(repo: Repo, worker: CatalogSync)
    assert Enum.sort(Enum.map(jobs, & &1.args["league_code"])) == ~w(BL1 FL1 PD PL SA)

    close_button = element(view, ~s(button[phx-click="recalculate_quotes"]))
    assert render_click(close_button) =~ "Recálculo de cierre encolado"
    assert render_click(close_button) =~ "Ya hay un recálculo de cierre pendiente"
    assert [close] = Oban.Testing.all_enqueued(repo: Repo, worker: QuoteClose)
    assert close.args == %{"mode" => "manual"}
    assert has_element?(view, "#operation-job-#{close.id}", "En cola")

    close
    |> Ecto.Changeset.change(state: "completed", attempt: 1)
    |> Repo.update!()

    send(view.pid, :refresh_operations)
    html = render(view)
    assert has_element?(view, "#operation-job-#{close.id}", "Completado")
    refute html =~ "test-admin-catalog-token"
    refute html =~ "Elixir.FootballMarket.Workers"
  end

  test "renders /__local/ops for administrators and allows triggering support jobs" do
    admin = create_admin!()
    admin_conn = build_conn() |> with_browser_session(admin)

    {:ok, view, html} = live(admin_conn, "/__local/ops")
    assert html =~ "Operaciones"
    assert has_element?(view, "#ops-health h2", "Salud del sistema")
    assert has_element?(view, "#ops-health [role=status]", "En vivo")
    assert has_element?(view, "#ops-health .ops-health-signal")
    assert has_element?(view, "#ops-health-checked time[datetime]", "UTC")
    assert has_element?(view, ~s(#ops-health a[href="/health/live"]), "Aplicación")
    assert has_element?(view, ~s(#ops-health a[href="/health/ready"]), "Disponibilidad")
    assert has_element?(view, ~s(#ops-health a[href="/health/info"]), "football_market")

    assert has_element?(
             view,
             ~s(#ops-health a[href="http://localhost:3000/d/football-market/football-market"]),
             "Grafana"
           )

    assert has_element?(view, "#ops-health dt", "PostgreSQL")
    assert has_element?(view, "#ops-health dt", "Redis")
    assert has_element?(view, "#ops-health dt", "Oban")

    previous_check = :sys.get_state(view.pid).socket.assigns.health_checked_at
    refreshed_html = render_click(view, "refresh", %{})
    assert refreshed_html =~ "Última comprobación"

    assert DateTime.after?(
             :sys.get_state(view.pid).socket.assigns.health_checked_at,
             previous_check
           )

    assert render_click(view, "run_job", %{"id" => %{"nested" => "value"}}) =~ "Operaciones"

    notice_html = render_click(view, "run_support_job", %{"job" => "quote_close"})
    assert notice_html =~ "Job auxiliar encolado"
  end

  test "investors can see new HTTP audit events and filtered parameters" do
    path = "/administration/audit-logs"
    investor = create_user!()

    assert build_conn() |> get(path) |> redirected_to(303) =~
             "/sign-in?return_to=%2Fadministration%2Faudit-logs"

    {:ok, view, initial} = build_conn() |> with_browser_session(investor) |> live(path)
    assert initial =~ "Auditoría web"
    assert has_element?(view, "nav a[href='/administration/audit-logs']")
    refute has_element?(view, "nav a[href='/administration']")

    static_request_id = "audit-static-000000000000000"

    assert build_conn()
           |> put_req_header("x-request-id", static_request_id)
           |> get("/robots.txt")
           |> response(200)

    request = get(build_conn(), "/health/live?page_size=732&password=audit-private-value")
    assert json_response(request, 200)
    [request_id] = get_resp_header(request, "x-request-id")

    assert Enum.any?(1..30, fn _attempt ->
             Process.sleep(100)
             has_element?(view, "#audit-log-entries td", ~s({"page_size":"732"}))
           end)

    assert has_element?(view, "#audit-log-entries th[scope=row]", "GET /health/live")
    assert has_element?(view, "#audit-log-entries td", "Anónimo")
    assert has_element?(view, "#audit-log-entries td", request_id)
    refute has_element?(view, "#audit-log-entries td", static_request_id)
    refute render(view) =~ "audit-private-value"

    view |> element(~s(button[phx-click="toggle_technical"])) |> render_click()
    assert has_element?(view, "#audit-log-entries td", static_request_id)

    filters = form(view, "#audit-log-filters")
    criteria = %{"query" => String.upcase(request_id), "method" => "GET", "status" => "2"}
    render_change(filters, %{"filters" => criteria})
    assert has_element?(view, "#audit-log-entries td", request_id)
    refute has_element?(view, "#audit-log-entries td", static_request_id)

    render_change(filters, %{"filters" => %{criteria | "method" => "POST"}})
    refute has_element?(view, "#audit-log-entries td", request_id)

    render_change(filters, %{"filters" => %{criteria | "status" => "5"}})
    assert has_element?(view, ".audit-empty", "Ninguna solicitud coincide")

    render_change(filters, %{"filters" => %{"query" => "", "method" => "", "status" => ""}})
    pause = element(view, ~s(button[phx-click="toggle_pause"]))
    assert render_click(pause) =~ "En pausa"
    paused_request = get(build_conn(), "/health/live")
    [paused_request_id] = get_resp_header(paused_request, "x-request-id")
    send(view.pid, :refresh_audit_logs)
    refute has_element?(view, "#audit-log-entries td", paused_request_id)
    assert render_click(pause) =~ "En vivo"
    assert has_element?(view, "#audit-log-entries td", paused_request_id)
  end

  test "business metrics dashboard is administrator-only and shows retained aggregates" do
    admin = create_admin!()
    investor = create_user!()

    %{league: premier} = create_catalog_fixture!()
    {:ok, bundesliga} = Catalog.create_league(%{code: "BL1", name: "Bundesliga"})

    anonymous = build_conn() |> get("/administration/business-metrics")

    assert redirected_to(anonymous, 303) =~
             "/sign-in?return_to=%2Fadministration%2Fbusiness-metrics"

    forbidden =
      build_conn() |> with_browser_session(investor) |> get("/administration/business-metrics")

    assert forbidden.status == 403

    {:ok, view, html} =
      build_conn() |> with_browser_session(admin) |> live("/administration/business-metrics")

    assert html =~ "Métricas del negocio"
    assert html =~ "Cotizaciones"
    assert html =~ "Órdenes de compra"
    assert html =~ "Actividad del portfolio"
    assert html =~ "Ámbitos importados"
    assert html =~ "Ligas más buscadas"
    refute html =~ "Trabajos en segundo plano"
    assert html =~ "Sin actividad registrada"
    assert html =~ "Datos retenidos localmente, corte:"
    assert has_element?(view, ".business-metrics-cutoff time[datetime]", "UTC")
    assert has_element?(view, ".business-metrics-summary dt", "Cotizaciones de rendimiento")
    assert has_element?(view, "#metrics-daily-heading", "Evolución diaria")
    assert has_element?(view, "#metrics-daily-trades time[datetime]", "Hoy")
    refute has_element?(view, "#metrics-league-searches")
    refute has_element?(view, "#metrics-order-states")

    {:ok, players, _html} =
      build_conn() |> with_browser_session(investor) |> live("/players?league_id=#{premier.id}")

    for league_id <- [premier.id, bundesliga.id, premier.id, "", Ecto.UUID.generate()] do
      render_submit(players, "search_players", %{"league_id" => league_id})
    end

    send(view.pid, :refresh_metrics)
    assert has_element?(view, "#metrics-league-searches > div:first-child dt", "Premier League")
    assert has_element?(view, "#metrics-league-searches > div:first-child dd", "2")
    assert has_element?(view, "#metrics-league-searches > div:last-child dt", "Bundesliga")
    assert has_element?(view, "#metrics-league-searches > div:last-child dd", "1")

    assert has_element?(
             view,
             "#metrics-daily-league-searches li:last-child .business-metrics-daily-value",
             "3"
           )
  end

  test "business metrics retains a stale snapshot during failure and refreshes after recovery" do
    admin = create_admin!()

    {:ok, view, initial} =
      build_conn() |> with_browser_session(admin) |> live("/administration/business-metrics")

    assert initial =~ "Datos retenidos localmente"
    Repo.query!("ALTER TABLE league_search_counts RENAME TO metrics_test_hidden_searches")

    try do
      {:ok, _unavailable_view, unavailable_html} =
        build_conn() |> with_browser_session(admin) |> live("/administration/business-metrics")

      assert unavailable_html =~ "business-metrics-unavailable"
      refute unavailable_html =~ "business-metrics-summary"

      send(view.pid, :refresh_metrics)
      stale_html = render(view)
      assert stale_html =~ "business-metrics-stale"
      assert stale_html =~ "Se muestran los últimos datos disponibles"
      assert stale_html =~ "Cotizaciones"
      assert has_element?(view, "#metrics-daily")

      Repo.query!("ALTER TABLE metrics_test_hidden_searches RENAME TO league_search_counts")
      send(view.pid, :refresh_metrics)
      recovered_html = render(view)
      refute recovered_html =~ "business-metrics-stale"
      refute recovered_html =~ "business-metrics-unavailable"
      assert recovered_html =~ "Datos retenidos localmente"
    after
      Repo.query(
        "ALTER TABLE IF EXISTS metrics_test_hidden_searches RENAME TO league_search_counts"
      )
    end
  end
end

defmodule FootballMarketWeb.AdminLiveTest do
  use FootballMarketWeb.ConnCase, async: false
  @moduletag :integration

  alias FootballMarket.Repo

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

  test "renders /__local/ops for administrators and allows triggering support jobs" do
    admin = create_admin!()
    admin_conn = build_conn() |> with_browser_session(admin)

    {:ok, view, html} = live(admin_conn, "/__local/ops")
    assert html =~ "Operaciones"
    assert html =~ "PostgreSQL"
    assert render_click(view, "run_job", %{"id" => %{"nested" => "value"}}) =~ "Operaciones"

    notice_html = render_click(view, "run_support_job", %{"job" => "quote_close"})
    assert notice_html =~ "Job auxiliar encolado"
  end

  test "business metrics dashboard is administrator-only and shows retained aggregates" do
    admin = create_admin!()
    investor = create_user!()

    Repo.insert!(%Oban.Job{state: "available", queue: "default", worker: "DashboardProbe"})

    anonymous = build_conn() |> get("/administration/business-metrics")

    assert redirected_to(anonymous, 303) =~
             "/sign-in?return_to=%2Fadministration%2Fbusiness-metrics"

    forbidden =
      build_conn() |> with_browser_session(investor) |> get("/administration/business-metrics")

    assert forbidden.status == 403

    {:ok, _view, html} =
      build_conn() |> with_browser_session(admin) |> live("/administration/business-metrics")

    assert html =~ "Métricas del negocio"
    assert html =~ "Cotizaciones"
    assert html =~ "Órdenes de compra"
    assert html =~ "Actividad del portfolio"
    assert html =~ "Importaciones"
    assert html =~ "Trabajos"
    assert html =~ "Disponibles"
    refute html =~ ">available<"
    assert html =~ "Sin actividad registrada"
    assert html =~ "Datos retenidos localmente, corte:"
  end

  test "business metrics retains a stale snapshot during failure and refreshes after recovery" do
    admin = create_admin!()

    {:ok, view, initial} =
      build_conn() |> with_browser_session(admin) |> live("/administration/business-metrics")

    assert initial =~ "Datos retenidos localmente"
    Repo.query!("ALTER TABLE oban_jobs RENAME TO metrics_test_hidden_jobs")

    try do
      {:ok, _unavailable_view, unavailable_html} =
        build_conn() |> with_browser_session(admin) |> live("/administration/business-metrics")

      assert unavailable_html =~ "business-metrics-unavailable"
      refute unavailable_html =~ "class=\"strategy-card\""

      send(view.pid, :refresh_metrics)
      stale_html = render(view)
      assert stale_html =~ "business-metrics-stale"
      assert stale_html =~ "Se muestran los últimos datos disponibles"
      assert stale_html =~ "Cotizaciones"

      Repo.query!("ALTER TABLE metrics_test_hidden_jobs RENAME TO oban_jobs")
      send(view.pid, :refresh_metrics)
      recovered_html = render(view)
      refute recovered_html =~ "business-metrics-stale"
      refute recovered_html =~ "business-metrics-unavailable"
      assert recovered_html =~ "Datos retenidos localmente"
    after
      Repo.query("ALTER TABLE IF EXISTS metrics_test_hidden_jobs RENAME TO oban_jobs")
    end
  end
end

defmodule FootballMarketWeb.AdminLiveTest do
  use FootballMarketWeb.ConnCase, async: false
  @moduletag :integration

  alias FootballMarket.Repo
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
    assert html =~ "PostgreSQL"
    assert render_click(view, "run_job", %{"id" => %{"nested" => "value"}}) =~ "Operaciones"

    notice_html = render_click(view, "run_support_job", %{"job" => "quote_close"})
    assert notice_html =~ "Job auxiliar encolado"
  end
end

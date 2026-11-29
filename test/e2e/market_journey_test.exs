defmodule FootballMarket.E2E.MarketJourneyTest do
  use FootballMarketWeb.ConnCase, async: false
  @moduletag :e2e

  alias FootballMarket.{Catalog, Market, Quotes, Ranking, Repo, Statistics}
  alias FootballMarket.Market.OrderEvaluation
  alias FootballMarket.Workers.QuoteClose
  alias FootballMarketWeb.PortfolioComponents

  @tag timeout: 120_000

  test "complete end-to-end investor and administrator market lifecycle" do
    # 1. Admin & investor accounts + catalog + initial 100-token issuance
    admin = create_admin!("admin@e2e.example.com")
    investor = create_user!("investor@e2e.example.com")
    fixture = create_catalog_fixture!()
    {:ok, %{outcome: :issued}} = Market.initialize_player(fixture.player.id)
    {:ok, _} = Market.credit_account(investor.id, Decimal.new("1000.00"))
    {:ok, _} = Market.credit_account(admin.id, Decimal.new("1000.00"))

    # 2. Admin activates strategy and publishes a quote from recorded match statistics
    %{mapping: mapping} = create_active_strategy_and_mapping!(fixture.positions)
    published = record_performance_and_quote!(fixture, mapping.id, %{goals: 2, assists: 1})
    assert published.quote.performance_sequence == 1

    {:ok, defender} =
      Catalog.create_player(%{
        team_id: fixture.home_team.id,
        position_id: fixture.positions.def.id,
        catalog_identity: "e2e-defender",
        display_name: "E2E Defender"
      })

    {:ok, %{outcome: :issued}} = Market.initialize_player(defender.id)

    defender_fixture = %{fixture | player: defender}

    defender_quote =
      record_performance_and_quote!(defender_fixture, mapping.id, %{
        goals: 1,
        assists: 0,
        shots_on_target: 0,
        tackles: 8,
        interceptions: 6
      })

    # 3. Verify ranking includes the quoted player
    assert {:ok,
            %{entries: [%{player_id: pid, position: 1}, %{player_id: second_id, position: 2}]}} =
             Ranking.read()

    assert pid == fixture.player.id
    assert second_id == defender.id
    assert Decimal.compare(published.quote.unit_price, defender_quote.quote.unit_price) == :gt

    # 4. Investor buys tokens via REST API
    jwt_conn = build_conn() |> with_jwt(investor)

    buy_resp =
      jwt_conn
      |> post("/api/purchases", %{
        "player_id" => fixture.player.id,
        "quantity" => 3,
        "request_key" => "e2e-buy-1"
      })
      |> json_response(200)

    assert buy_resp["data"]["quantity"] == 3

    # 5. Investor places a conditional buy order that executes automatically on recovery pass
    expires = DateTime.add(DateTime.utc_now(), 3600, :second) |> DateTime.to_iso8601()

    order_resp =
      jwt_conn
      |> post("/api/conditional-orders", %{
        "player_id" => fixture.player.id,
        "quantity" => 1,
        "maximum_unit_price" =>
          published.quote.unit_price
          |> Decimal.add(Decimal.new("10.00"))
          |> Decimal.to_string(:normal),
        "expires_at" => expires
      })
      |> json_response(201)

    order_id = order_resp["data"]["id"]
    assert :ok = OrderEvaluation.recover()

    final_order = jwt_conn |> get("/api/conditional-orders/#{order_id}") |> json_response(200)
    assert final_order["data"]["status"] == "executed"

    # 6. Investor sells 1 token and verifies live browser workspace & portfolio analytics
    sell_resp =
      jwt_conn
      |> post("/api/sales", %{
        "player_id" => fixture.player.id,
        "quantity" => 1,
        "request_key" => "e2e-sell-1"
      })
      |> json_response(200)

    assert sell_resp["data"]["quantity"] == 1

    alloc = jwt_conn |> get("/api/portfolio/allocation") |> json_response(200)
    assert hd(alloc["data"]["positions"])["quantity"] == 3

    browser_conn = build_conn() |> with_browser_session(investor)
    {:ok, portfolio, html} = live(browser_conn, "/portfolio")
    assert html =~ fixture.player.display_name
    GenServer.stop(portfolio.pid)
    assert {:ok, %{recorded_match_count: 1}} = Statistics.recorded_summary(fixture.player)
    assert {:ok, _} = Quotes.latest(fixture.player.id)

    assert_live_references(
      browser_conn,
      fixture.player.id,
      published.quote,
      buy_resp,
      final_order
    )

    assert_missing_quote_values(investor, fixture.player.id)

    # Switch from General to Por posición, run the queued market close, and
    # verify that both prices and ranking use the newly active configuration.
    admin_conn = build_conn() |> with_browser_session(admin)
    {:ok, admin_view, _html} = live(admin_conn, "/administration")
    admin_assigns = :sys.get_state(admin_view.pid).socket.assigns
    position_version = Enum.find(admin_assigns.versions, &(&1.strategy_id == "position_aware"))

    assert position_version

    activation_html =
      render_click(admin_view, "activate", %{"version_id" => position_version.id})

    assert activation_html =~ "Estrategia activa actualizada"
    assert activation_html =~ "Recálculo de cierre encolado"
    assert has_element?(admin_view, "#strategy-position_aware .active-configuration", "Activa")

    assert [%Oban.Job{} = close_job] = Oban.Testing.all_enqueued(repo: Repo, worker: QuoteClose)
    assert has_element?(admin_view, "#operation-job-#{close_job.id}", "En cola")

    {:ok, pending_player_view, _html} =
      live(browser_conn, "/players?player_id=#{fixture.player.id}")

    assert has_element?(pending_player_view, "#quote-recalculation-pending")
    GenServer.stop(pending_player_view.pid)

    assert :ok = QuoteClose.perform(%Oban.Job{args: close_job.args})

    assert {:ok, recalculated_forward} = Quotes.latest(fixture.player.id)
    assert {:ok, recalculated_defender} = Quotes.latest(defender.id)
    assert recalculated_forward.configuration_version_id == position_version.id
    assert recalculated_defender.configuration_version_id == position_version.id
    assert Decimal.compare(recalculated_forward.unit_price, published.quote.unit_price) == :gt

    assert Decimal.compare(recalculated_defender.unit_price, recalculated_forward.unit_price) ==
             :gt

    assert {:ok, %{configuration: active, entries: [leader, runner_up]}} = Ranking.read()
    assert active.id == position_version.id
    assert leader.player_id == defender.id
    assert leader.quote_id == recalculated_defender.id
    assert runner_up.player_id == fixture.player.id
    assert runner_up.quote_id == recalculated_forward.id

    assert {:ok, forward_history} = Quotes.list_history(fixture.player.id)
    assert Enum.any?(forward_history, &(&1.id == published.quote.id))
    assert Enum.any?(forward_history, &(&1.id == recalculated_forward.id))

    close_job
    |> Ecto.Changeset.change(state: "completed", attempt: 1)
    |> Repo.update!()

    send(admin_view.pid, :refresh_operations)
    assert has_element?(admin_view, "#operation-job-#{close_job.id}", "Completado")
    GenServer.stop(admin_view.pid)

    {:ok, player_view, player_html} =
      browser_conn |> live("/players?player_id=#{fixture.player.id}")

    assert player_html =~ Decimal.to_string(recalculated_forward.unit_price, :normal)
    provenance = player_view |> element("#quote-provenance") |> render()
    assert provenance =~ recalculated_forward.id
    assert provenance =~ position_version.id
    GenServer.stop(player_view.pid)

    {:ok, ranking_view, ranking_html} = live(browser_conn, "/ranking")
    assert ranking_html =~ "Por posición"
    assert ranking_html =~ Decimal.to_string(recalculated_defender.unit_price, :normal)
    [first_rank, second_rank] = :sys.get_state(ranking_view.pid).socket.assigns.ranking.entries
    assert first_rank.player_id == defender.id
    assert second_rank.player_id == fixture.player.id
    GenServer.stop(ranking_view.pid)

    assert_browser_parity(investor, fixture, recalculated_forward, published.quote)
  end

  defp assert_missing_quote_values(investor, player_id) do
    actor = actor_for(investor)
    assert {:ok, allocation} = Market.portfolio_allocation(actor)
    assert [position] = allocation.positions

    today = Date.utc_today()
    assert {:ok, history} = Market.portfolio_history(actor, %{from: today, to: today})
    assert [point] = history.points

    missing_totals = %{
      market_value: nil,
      unrealized_profit_loss: nil,
      total_profit_loss: nil,
      valuation_complete: false,
      missing_quote_player_ids: [player_id]
    }

    allocation = %{
      allocation
      | positions: [
          %{position | quote: nil, market_value: nil, unrealized_profit_loss: nil, weight: nil}
        ],
        totals: Map.merge(allocation.totals, missing_totals)
    }

    html =
      render_component(&PortfolioComponents.portfolio_tables/1,
        allocation: allocation,
        portfolio_history: %{history | points: [Map.merge(point, missing_totals)]}
      )

    document = LazyHTML.from_fragment(html)
    assert text_at(document, "#allocation-missing-quotes") =~ player_id
    assert text_at(document, "#portfolio-allocation-table tbody td:nth-child(5)") == "Sin datos"

    assert text_at(document, "#portfolio-allocation-table tbody td:last-child") =~
             "Sin cotización disponible"

    assert text_at(document, "#portfolio-history-table tbody td:nth-of-type(2)") == "Sin datos"
    assert text_at(document, "#portfolio-history-table tbody td:last-child") == player_id
  end

  defp text_at(document, selector),
    do: document |> LazyHTML.query(selector) |> LazyHTML.text() |> String.trim()

  defp assert_browser_parity(investor, fixture, quote, transaction_quote) do
    spectator = create_user!("spectator-#{System.unique_integer([:positive])}@e2e.example.com")

    assert {:ok, second_player} =
             Catalog.create_player(%{
               team_id: fixture.player.team_id,
               position_id: fixture.player.position_id,
               catalog_identity: "saka-junior",
               display_name: "Bukayo Saka Junior"
             })

    assert {:ok, server} =
             start_supervised({Bandit, plug: @endpoint, ip: {127, 0, 0, 1}, port: 0})

    assert {:ok, {{127, 0, 0, 1}, port}} = ThousandIsland.listener_info(server)

    current_value = Decimal.mult(quote.unit_price, 2)
    historical_value = Decimal.mult(transaction_quote.unit_price, 2)
    purchase_expenditure = Decimal.mult(transaction_quote.unit_price, 4)

    arguments = %{
      player: fixture.player.id,
      nextPlayer: second_player.id,
      name: fixture.player.display_name,
      filters: %{
        league_id: fixture.league.id,
        team_id: fixture.player.team_id,
        position_id: fixture.player.position_id
      },
      marketValue: Decimal.to_string(current_value, :normal),
      portfolioValues:
        Enum.map(
          [
            current_value,
            historical_value,
            purchase_expenditure,
            historical_value,
            historical_value,
            Decimal.new(0),
            Decimal.sub(current_value, historical_value),
            Decimal.sub(current_value, historical_value)
          ],
          &Decimal.to_string(&1, :normal)
        ),
      closedPortfolioValues:
        Enum.map(
          [
            Decimal.new(0),
            Decimal.new(0),
            purchase_expenditure,
            Decimal.add(historical_value, current_value),
            Decimal.sub(historical_value, current_value),
            Decimal.sub(current_value, historical_value),
            Decimal.new(0),
            Decimal.sub(current_value, historical_value)
          ],
          &Decimal.to_string(&1, :normal)
        ),
      date: Date.utc_today()
    }

    {output, status} =
      System.cmd("node", ["scripts/openapi/e2e_parity.mjs", "http://127.0.0.1:#{port}"],
        env: [
          {"E2E_PARITY", Jason.encode!(arguments)},
          {"E2E_EMAIL", investor.email},
          {"E2E_PASSWORD", investor.password},
          {"E2E_SPECTATOR_EMAIL", spectator.email},
          {"E2E_SPECTATOR_PASSWORD", spectator.password}
        ],
        stderr_to_stdout: true
      )

    assert status == 0, output
    assert output == "E2E_PARITY status=complete\n"
  end

  defp assert_live_references(conn, player_id, quote, purchase, order) do
    date = DateTime.to_date(quote.effective_at)
    {:ok, card, _html} = live(conn, "/players?player_id=#{player_id}&date=#{date}")

    for selector <- ["#quote-provenance", "#dated-quote-provenance"] do
      details = card |> element(selector) |> render()
      assert details =~ quote.id
      assert details =~ quote.configuration_version_id
      assert details =~ quote.mapping_id
      assert details =~ quote.calculation_id
    end

    {:ok, transactions, _html} = live(conn, "/transactions")
    purchase_id = purchase["data"]["id"]

    assert transactions |> element("#transaction-#{purchase_id} details code") |> render() =~
             quote.id

    GenServer.stop(transactions.pid)

    {:ok, ranking, _html} = live(conn, "/ranking")
    ranking_details = ranking |> element("#ranking-player-#{player_id} details") |> render()
    assert ranking_details =~ quote.id
    assert ranking_details =~ quote.configuration_version_id
    GenServer.stop(ranking.pid)

    {:ok, orders, _html} = live(conn, "/conditional-orders")
    order_id = order["data"]["id"]

    assert orders |> element("#conditional-order-#{order_id}") |> render() =~
             quote.id

    GenServer.stop(orders.pid)

    request_key = :sys.get_state(card.pid).socket.assigns.trade_key

    render_submit(card, "trade", %{
      "side" => "sell",
      "quantity" => "1",
      "request_key" => request_key
    })

    confirmation = card |> element("#trade-confirmation") |> render()
    assert confirmation =~ request_key
    assert confirmation =~ quote.id
    assert confirmation =~ quote.configuration_version_id
    assert confirmation =~ quote.mapping_id
    GenServer.stop(card.pid)
  end
end

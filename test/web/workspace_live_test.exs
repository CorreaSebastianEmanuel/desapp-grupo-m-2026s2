defmodule FootballMarketWeb.WorkspaceLiveTest do
  use FootballMarketWeb.ConnCase, async: false
  @moduletag :integration

  test "renders all workspace LiveView tabs and executes live trade and order actions" do
    market = create_tradable_market!("1000.00")
    conn = build_conn() |> with_browser_session(market.investor)

    # /players list & player card
    {:ok, view, html} = live(conn, "/players")
    refute html =~ market.player.display_name
    assert html =~ "Para explorar sin nombre"

    html =
      render_submit(view, "search_players", %{
        "player_search" => "",
        "league_id" => "",
        "team_id" => "",
        "position_id" => "",
        "page_size" => "25"
      })

    assert html =~ market.player.display_name

    {:ok, card_view, card_html} = live(conn, "/players?player_id=#{market.player.id}")
    assert card_html =~ market.player.display_name
    assert card_html =~ Decimal.to_string(market.quote.unit_price, :normal)

    # Execute a live buy through the trade event
    trade_key = :sys.get_state(card_view.pid).socket.assigns.trade_key

    after_buy =
      render_submit(card_view, "trade", %{
        "side" => "buy",
        "quantity" => "2",
        "request_key" => trade_key
      })

    assert after_buy =~ "Operación confirmada."

    # /portfolio reflects the purchased position
    {:ok, _port_view, port_html} = live(conn, "/portfolio")
    assert port_html =~ market.player.display_name

    # /transactions reflects the purchase
    {:ok, _tx_view, tx_html} = live(conn, "/transactions")
    assert tx_html =~ market.player.display_name

    # /ranking lists the quoted player
    {:ok, _rank_view, rank_html} = live(conn, "/ranking")
    assert rank_html =~ market.player.display_name

    # /conditional-orders create and cancel via LiveView
    {:ok, order_view, _order_html} =
      live(conn, "/conditional-orders?player_id=#{market.player.id}")

    future =
      DateTime.add(DateTime.utc_now(), 3600, :second) |> Calendar.strftime("%Y-%m-%dT%H:%M")

    created_html =
      render_submit(order_view, "create_order", %{
        "player_id" => market.player.id,
        "quantity" => "1",
        "maximum_unit_price" => "1.00",
        "expires_at" => future
      })

    assert created_html =~ "Orden creada."
    assert created_html =~ "Pendiente"
  end

  test "explains that purchases and conditional orders wait for a performance quote" do
    market = create_issuance_only_market!()
    conn = build_conn() |> with_browser_session(market.investor)

    {:ok, view, html} = live(conn, "/players?player_id=#{market.player.id}")

    assert html =~ "VALOR INICIAL DE EMISIÓN"
    assert has_element?(view, "#player-performance-quote-unavailable")
    assert has_element?(view, "#trade-form button.trade-action-buy[disabled]")
    refute has_element?(view, "a.conditional-trade-link")

    assert html =~ "No se pueden comprar tokens hasta que se publique una cotización positiva."
  end

  test "the open player card moves from searching to valuation to a confirmed purchase before close" do
    create_admin!()
    investor = create_user!()
    fixture = create_catalog_fixture!()
    create_active_strategy_and_mapping!(fixture.positions)

    Application.put_env(:football_market, FootballMarket.Statistics.Freshness,
      refresh_options_by_scope: %{
        {"PL", 2026, 2027} => [source_ref: "fotmob-public-html"]
      }
    )

    conn = build_conn() |> with_browser_session(investor)
    {:ok, view, _} = live(conn, "/players?player_id=#{fixture.player.id}")

    assert has_element?(
             view,
             "#player-preparation-announcement[role=status] #player-statistics-preparing",
             fixture.player.display_name
           )

    assert has_element?(view, "#player-preparation [aria-current=step]", "Verificar estadísticas")
    assert has_element?(view, "#player-preparation .player-preparation-scan")
    refute has_element?(view, "#player-card .player-detail-grid")
    refute has_element?(view, "#player-statistics-unavailable")

    kickoff = DateTime.utc_now() |> DateTime.add(-3_600, :second)

    assert {:ok, %{performances_added: 1}} =
             import_verified_performance(fixture, "first-match", kickoff)

    send(view.pid, :statistics_card_refresh)
    assert has_element?(view, "#player-statistics")

    assert has_element?(
             view,
             "#player-preparation-announcement[role=status] #player-quote-preparing",
             "primera cotización"
           )

    assert is_reference(:sys.get_state(view.pid).socket.assigns.statistics_refresh_timer)
    refute has_element?(view, "#trade-form")

    second_kickoff = DateTime.add(kickoff, 60, :second)

    assert {:ok, %{performances_added: 1}} =
             import_verified_performance(fixture, "second-match", second_kickoff)

    assert {:ok, %{performances_added: 0}} =
             import_verified_performance(fixture, "second-match", second_kickoff)

    assert %{success: 2} = Oban.drain_queue(queue: :quote_calculation)
    send(view.pid, :statistics_card_refresh)

    refute has_element?(view, "#player-preparation")
    assert has_element?(view, "#trade-form button.trade-action-buy:not([disabled])")

    html =
      render_submit(view, "trade", %{
        "side" => "buy",
        "quantity" => "1",
        "request_key" => :sys.get_state(view.pid).socket.assigns.trade_key
      })

    assert html =~ "Operación confirmada."

    assert {:ok, %{performance_sequence: 1} = quote} =
             FootballMarket.Quotes.latest(fixture.player.id)

    assert {:ok, %{performances_added: 1}} =
             import_verified_performance(
               fixture,
               "later-match",
               DateTime.add(kickoff, 120, :second)
             )

    assert %{success: 0} = Oban.drain_queue(queue: :quote_calculation)
    assert {:ok, ^quote} = FootballMarket.Quotes.latest(fixture.player.id)
  end

  defp import_verified_performance(fixture, identity, kickoff) do
    FootballMarket.Statistics.import_performances(
      fixture.season.id,
      [
        %{
          match: %{
            home_team_id: fixture.home_team.id,
            away_team_id: fixture.away_team.id,
            match_identity: identity,
            kickoff_at: kickoff
          },
          performances: [
            %{
              player_id: fixture.player.id,
              team_id: fixture.home_team.id,
              position_id: fixture.player.position_id,
              minutes_played: 90,
              goals: 2,
              assists: 1,
              shots_on_target: 4,
              tackles: 2,
              interceptions: 1,
              saves: 0,
              goals_conceded: 0,
              yellow_cards: 0,
              red_cards: 0
            }
          ]
        }
      ],
      provider: "fotmob-public-html",
      player_id: fixture.player.id
    )
  end

  test "does not query catalog results until search or explicit browse is submitted" do
    fixture = create_catalog_fixture!()
    conn = build_conn() |> with_browser_session(create_user!())

    {:ok, view, html} = live(conn, "/players")
    refute html =~ fixture.player.display_name
    refute has_element?(view, "#player-search-results")
    assert has_element?(view, ".catalog-hint", "Para explorar sin nombre")
    assert :sys.get_state(view.pid).socket.assigns.search_performed == false

    browsed =
      render_submit(view, "search_players", %{
        "player_search" => "",
        "league_id" => "",
        "team_id" => "",
        "position_id" => ""
      })

    assert browsed =~ fixture.player.display_name
    assert :sys.get_state(view.pid).socket.assigns.search_performed == true
  end

  test "returning to an untouched catalog clears the prior search error" do
    conn = build_conn() |> with_browser_session(create_user!())
    {:ok, view, error_html} = live(conn, "/players?league_id=not-a-uuid")

    assert error_html =~ "La búsqueda no está disponible temporalmente"
    assert :sys.get_state(view.pid).socket.assigns.player_search_unavailable

    reset_html = view |> element("#catalog-reset") |> render_click()

    refute reset_html =~ "La búsqueda no está disponible temporalmente"
    refute has_element?(view, "#player-search-results")
    assert has_element?(view, ".catalog-hint", "Para explorar sin nombre")
    refute :sys.get_state(view.pid).socket.assigns.player_search_unavailable
    assert is_nil(:sys.get_state(view.pid).socket.assigns.scouting_status)
  end

  test "keeps the workspace connected when a form event has malformed values or missing state" do
    market = create_tradable_market!()
    conn = with_browser_session(build_conn(), market.investor)
    {:ok, players, _} = live(conn, "/players")
    malformed = %{"nested" => "value"}

    assert is_binary(render_submit(players, "search_players", %{"player_search" => malformed}))
    assert is_binary(render_submit(players, "search_players", %{"league_id" => malformed}))
    assert is_binary(render_change(players, "quote_date", %{"date" => "2026-11-25"}))
    {:ok, card, _} = live(conn, "/players?player_id=#{market.player.id}")
    assert is_binary(render_change(card, "quote_date", %{"date" => malformed}))
    assert is_binary(render_change(card, "trade_preview", %{"quantity" => malformed}))

    assert render_submit(card, "trade", %{"side" => "buy", "quantity" => malformed}) =~
             "Ingresá una cantidad"

    {:ok, portfolio, _} = live(conn, "/portfolio")
    assert is_binary(render_change(portfolio, "portfolio_range", %{"from" => malformed}))

    {:ok, transactions, _} = live(conn, "/transactions")

    assert is_binary(
             render_change(transactions, "transaction_page_size", %{"page_size" => malformed})
           )

    {:ok, orders, _} = live(conn, "/conditional-orders")

    assert render_submit(orders, "create_order", %{"quantity" => malformed}) =~
             "Revisá el jugador"

    assert is_binary(render_click(orders, "cancel_order", %{}))
  end

  test "shows buy and sell confirmations, investor holdings, and operation history" do
    market = create_tradable_market!()
    conn = with_browser_session(build_conn(), market.investor)
    {:ok, card, _} = live(conn, "/players?player_id=#{market.player.id}")

    buy_request_key = :sys.get_state(card.pid).socket.assigns.trade_key

    buy_html =
      render_submit(card, "trade", %{
        "side" => "buy",
        "quantity" => "4",
        "request_key" => buy_request_key
      })

    assert buy_html =~ "Operación confirmada."
    assert buy_html =~ "Detalles de la operación confirmada"
    assert buy_html =~ "Precio unitario"
    assert buy_html =~ "Total"
    assert buy_html =~ "Cotización efectiva"

    buy_record = :sys.get_state(card.pid).socket.assigns.trade_record
    assert buy_record.type == "buy"

    render_click(card, "new_trade", %{})
    sell_request_key = :sys.get_state(card.pid).socket.assigns.trade_key

    sell_html =
      render_submit(card, "trade", %{
        "side" => "sell",
        "quantity" => "1",
        "request_key" => sell_request_key
      })

    assert sell_html =~ "Operación confirmada."
    sell_record = :sys.get_state(card.pid).socket.assigns.trade_record
    assert sell_record.type == "sell"

    {:ok, _portfolio, portfolio_html} = live(conn, "/portfolio")
    assert portfolio_html =~ "Cantidad"
    assert portfolio_html =~ "Costo promedio"
    assert portfolio_html =~ "Valor estimado"
    assert portfolio_html =~ "Ganancia/pérdida realizada"
    assert portfolio_html =~ "Ganancia/pérdida no realizada"
    assert portfolio_html =~ "3</td>"

    expected_quote =
      market.quote.unit_price |> Decimal.normalize() |> Decimal.to_string(:normal)

    assert portfolio_html =~ expected_quote
    assert portfolio_html =~ "0.00"

    {:ok, transactions, transactions_html} = live(conn, "/transactions")
    assert transactions_html =~ "Historial de operaciones"
    assert transactions_html =~ market.player.display_name
    assert transactions_html =~ buy_record.id
    assert transactions_html =~ sell_record.id
    assert transactions_html =~ market.quote.id
    assert transactions_html =~ "Compra"
    assert transactions_html =~ "Venta"

    paged_html =
      render_change(transactions, "transaction_page_size", %{"page_size" => "1"})

    assert paged_html =~ "id=\"transactions-next\""
    assert paged_html =~ "page_size=1"
  end

  test "shows a rejected purchase without a success confirmation" do
    market = create_tradable_market!(nil)
    conn = with_browser_session(build_conn(), market.investor)
    {:ok, card, _} = live(conn, "/players?player_id=#{market.player.id}")

    html =
      render_submit(card, "trade", %{
        "side" => "buy",
        "quantity" => "99",
        "request_key" => :sys.get_state(card.pid).socket.assigns.trade_key
      })

    assert html =~ "No tenés créditos suficientes."
    refute html =~ "Operación confirmada."
    refute html =~ "trade-confirmation"
  end

  test "portfolio and operation history are scoped to the authenticated investor" do
    market = create_tradable_market!()

    {:ok, _purchase} =
      FootballMarket.Market.purchase(actor_for(market.investor), %{
        player_id: market.player.id,
        quantity: 2,
        request_key: "owner-only"
      })

    other_user = create_user!()
    conn = with_browser_session(build_conn(), other_user)

    {:ok, _portfolio, portfolio_html} = live(conn, "/portfolio")
    assert portfolio_html =~ "Tu portafolio empieza acá"
    refute portfolio_html =~ market.player.display_name

    {:ok, _transactions, transactions_html} = live(conn, "/transactions")
    assert transactions_html =~ "Todavía no hay operaciones."
    refute transactions_html =~ market.player.display_name
  end
end

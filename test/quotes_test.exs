defmodule FootballMarket.QuotesTest do
  use FootballMarket.DataCase, async: false
  @moduletag :integration

  alias FootballMarket.{Market, Quotes, Sync}
  alias FootballMarket.Valuation.Configurations
  alias FootballMarket.Workers.QuoteClose

  test "saves mappings, calculates and publishes quotes atomically, and serves latest/history/at" do
    _admin = create_admin!()
    fixture = create_catalog_fixture!()
    {:ok, _} = Market.initialize_player(fixture.player.id)
    %{mapping: mapping} = create_active_strategy_and_mapping!(fixture.positions)

    published = record_performance_and_quote!(fixture, mapping.id, %{goals: 2, assists: 2})
    assert published.calculation.status == "successful"
    assert published.quote.performance_sequence == 1
    assert Decimal.equal?(published.quote.unit_price, Decimal.new("70.00"))

    # Idempotent repeat returns the exact same calculation and quote
    window = %{
      player_id: fixture.player.id,
      season_id: fixture.season.id,
      week_start: published.calculation.week_start,
      week_end: published.calculation.week_end
    }

    assert {:ok, repeated} = Quotes.calculate_and_publish(window, :active, mapping.id)
    assert repeated.calculation.id == published.calculation.id
    assert repeated.quote.id == published.quote.id

    # Latest, history, and as-of-date queries
    assert {:ok, latest} = Quotes.latest(fixture.player.id)
    assert latest.id == published.quote.id

    assert {:ok, history} = Quotes.list_history(fixture.player.id)
    assert length(history) == 2
    assert hd(history).rule_id == "initial_issuance"
    assert List.last(history).id == published.quote.id

    today = DateTime.to_date(published.quote.effective_at)
    assert {:ok, at_today} = Quotes.at_date(fixture.player.id, today)
    assert at_today.id == published.quote.id

    assert {:error, :quote_not_found} = Quotes.at_date(fixture.player.id, ~D[2020-01-01])
  end

  test "claims and acknowledges pending quote evaluation events and runs nightly close" do
    market = create_tradable_market!()
    events = Quotes.pending_evaluations()
    assert length(events) == 1
    event = hd(events)

    assert {:ok, %{fence: 1}} = Quotes.claim_evaluation(event.id)
    assert {:error, :already_leased} = Quotes.claim_evaluation(event.id)
    assert :ok = Quotes.acknowledge_evaluation(event.id, 1, "receipt-1")
    assert Quotes.pending_evaluations() == []

    assert {:ok, %{calculated: _, skipped: _}} = Quotes.Closing.run_close()
    assert {:ok, _} = Quotes.latest(market.player.id)
  end

  test "queued strategy closes pin their configuration and do not collide across switches" do
    market = create_tradable_market!("1000.00")
    original = record_performance_and_quote!(market, market.mapping.id, %{goals: 2, assists: 1})
    admin = actor_for(market.admin)
    {:ok, [general, by_position]} = Configurations.ensure_presets()
    {:ok, active} = Configurations.active()

    assert {:ok, %{version: selected}} =
             Configurations.activate_for(admin, by_position.id, active.id)

    assert selected.id == by_position.id
    assert {:ok, by_position_job} = Sync.run_support_job({:quote_close, by_position.id})

    assert {:ok, %{version: selected_again}} =
             Configurations.activate_for(admin, general.id, by_position.id)

    assert selected_again.id == general.id
    assert {:ok, general_job} = Sync.run_support_job({:quote_close, general.id})
    refute by_position_job.id == general_job.id
    assert by_position_job.args["configuration_version_id"] == by_position.id
    assert general_job.args["configuration_version_id"] == general.id

    # Finish the newer close first and the older close last. Each work item
    # still writes only its captured strategy; current reads stay on General.
    assert :ok = QuoteClose.perform(%Oban.Job{args: general_job.args})
    assert :ok = QuoteClose.perform(%Oban.Job{args: by_position_job.args})

    assert {:ok, active_quote} = Quotes.active_latest(market.player.id)
    assert active_quote.configuration_version_id == general.id

    assert {:ok, any_latest} = Quotes.latest(market.player.id)
    assert any_latest.configuration_version_id == by_position.id
    assert any_latest.id != active_quote.id

    assert {:ok, history} = Quotes.list_history(market.player.id)
    assert Enum.any?(history, &(&1.id == original.quote.id))
    assert Enum.any?(history, &(&1.configuration_version_id == general.id))
    assert Enum.any?(history, &(&1.configuration_version_id == by_position.id))

    assert {:ok, %{configuration: ranking_configuration, entries: [entry]}} =
             FootballMarket.Ranking.read()

    assert ranking_configuration.id == general.id
    assert entry.quote_id == active_quote.id

    count_before_retry = length(history)
    assert :ok = QuoteClose.perform(%Oban.Job{args: general_job.args})
    assert {:ok, history_after_retry} = Quotes.list_history(market.player.id)
    assert length(history_after_retry) == count_before_retry
  end

  test "the displayed quote window uses the saved performances even after a later import" do
    create_admin!()
    fixture = create_catalog_fixture!()
    {:ok, _} = Market.initialize_player(fixture.player.id)
    {:ok, initial} = Quotes.latest(fixture.player.id)
    assert Quotes.performance_window(initial) == nil

    %{mapping: mapping} = create_active_strategy_and_mapping!(fixture.positions)
    first = record_performance_and_quote!(fixture, mapping.id)
    record_performance_and_quote!(fixture, mapping.id, %{kickoff_at: first.match.kickoff_at})

    assert %{from: start_at, to: end_at, performances: [row]} =
             Quotes.performance_window(first.quote)

    assert {start_at, end_at} == {first.calculation.week_start, first.calculation.week_end}
    assert row.match.id == first.match.id
    assert row.goals == first.performance.goals
  end
end

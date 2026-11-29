defmodule FootballMarket.OrdersTest do
  use FootballMarket.DataCase, async: false
  @moduletag :integration

  alias FootballMarket.Market
  alias FootballMarket.Market.OrderEvaluation
  alias FootballMarket.Market.{Holding, Purchase}
  alias FootballMarket.Quotes
  alias FootballMarket.Repo
  alias FootballMarket.Workers.ConditionalOrderEvaluation

  test "purchase waits for a performance quote when only the issuance reference exists" do
    market = create_issuance_only_market!("1000.00")
    investor = actor_for(market.investor)
    before_purchases = Repo.aggregate(Purchase, :count)
    {:ok, before_balance} = Market.credit_balance(investor)

    assert {:error, %{kind: :quote_unavailable}} =
             Market.purchase(investor, %{
               player_id: market.player.id,
               quantity: 1,
               request_key: "no-performance-quote"
             })

    {:ok, order} =
      create_order(market, investor, 1, Decimal.new("100.00"))

    assert {:ok, pending} = Market.evaluate_conditional_order(order.id)
    assert pending.status == "pending"
    assert pending.execution == nil
    assert Repo.aggregate(Purchase, :count) == before_purchases
    assert {:ok, unchanged_balance} = Market.credit_balance(investor)
    assert Decimal.equal?(unchanged_balance, before_balance)

    kickoff = DateTime.add(DateTime.utc_now(), -7_200, :second) |> DateTime.truncate(:microsecond)

    published =
      record_performance_and_quote!(market, market.mapping.id, %{goals: 1, kickoff_at: kickoff})

    assert {:ok, executed} = Market.evaluate_conditional_order(order.id)
    assert executed.status == "executed"
    assert executed.execution.purchase_id
    assert Repo.get!(Purchase, executed.execution.purchase_id).quote_id == published.quote.id
    assert Repo.aggregate(Purchase, :count) == before_purchases + 1
  end

  test "creation enqueues evaluation and worker executes exactly once" do
    market = create_tradable_market!("1000.00")
    investor = actor_for(market.investor)
    {:ok, before_balance} = Market.credit_balance(investor)
    before_purchases = Repo.aggregate(Purchase, :count)

    {:ok, order} = create_order(market, investor, 2, market.quote.unit_price)

    assert order.status == "pending"

    assert [%Oban.Job{args: %{"source" => "order", "order_id" => id}}] =
             Oban.Testing.all_enqueued(repo: Repo, worker: ConditionalOrderEvaluation)

    assert id == order.id

    assert :ok =
             ConditionalOrderEvaluation.perform(%Oban.Job{
               args: %{"source" => "order", "order_id" => order.id}
             })

    assert {:ok, executed} = Market.get_conditional_order(investor, order.id)
    assert executed.status == "executed"
    assert executed.execution.purchase_id
    assert Repo.aggregate(Purchase, :count) == before_purchases + 1

    assert :ok =
             ConditionalOrderEvaluation.perform(%Oban.Job{
               args: %{"source" => "order", "order_id" => order.id}
             })

    assert {:ok, repeated} = Market.evaluate_conditional_order(order.id)
    assert repeated.status == "executed"
    assert repeated.execution.purchase_id == executed.execution.purchase_id
    assert Repo.aggregate(Purchase, :count) == before_purchases + 1
    assert {:ok, after_balance} = Market.credit_balance(investor)
    assert Decimal.compare(after_balance, before_balance) == :lt
  end

  test "price above limit remains pending and can be cancelled" do
    market = create_tradable_market!("1000.00")
    investor = actor_for(market.investor)
    {:ok, order} = create_order(market, investor, 1, Decimal.new("1.00"))

    assert {:ok, pending} = Market.evaluate_conditional_order(order.id)
    assert pending.status == "pending"

    assert {:ok, cancelled} = Market.cancel_conditional_order(investor, order.id)
    assert cancelled.status == "cancelled"
    assert {:ok, repeated_cancel} = Market.cancel_conditional_order(investor, order.id)
    assert repeated_cancel.status == "cancelled"
  end

  test "expired order becomes terminal when evaluated" do
    market = create_tradable_market!("1000.00")
    investor = actor_for(market.investor)
    {:ok, order} = create_order(market, investor, 1, market.quote.unit_price, 3)
    Process.sleep(3_100)

    assert :ok = OrderEvaluation.recover()
    assert {:ok, expired} = Market.get_conditional_order(investor, order.id)
    assert expired.status == "expired"
    assert expired.execution == nil
  end

  test "recovery uses a newly published quote and leaves an over-limit order pending" do
    market = create_tradable_market!("1000.00")
    investor = actor_for(market.investor)
    limit = Decimal.add(market.quote.unit_price, Decimal.new("0.01"))
    {:ok, order} = create_order(market, investor, 1, limit)

    kickoff = DateTime.add(DateTime.utc_now(), -7_200, :second) |> DateTime.truncate(:microsecond)

    published =
      record_performance_and_quote!(market, market.mapping.id, %{goals: 10, kickoff_at: kickoff})

    assert {:ok, latest} = Quotes.latest(market.player.id)
    assert latest.id == published.quote.id
    assert Decimal.compare(latest.unit_price, limit) == :gt

    assert :ok = OrderEvaluation.recover()
    assert {:ok, still_pending} = Market.get_conditional_order(investor, order.id)
    assert still_pending.status == "pending"
    assert still_pending.execution == nil
  end

  test "insufficient inventory rejects without creating a purchase" do
    market = create_tradable_market!("100000.00")
    investor = actor_for(market.investor)

    # Leave only one token with the initial recipient, then request two.
    assert {:ok, _} =
             Market.purchase(actor_for(market.investor), %{
               player_id: market.player.id,
               quantity: 99,
               request_key: "consume-inventory"
             })

    {:ok, order} =
      create_order(market, investor, 2, Decimal.add(market.quote.unit_price, Decimal.new("5.00")))

    assert :ok = OrderEvaluation.recover()

    assert {:ok, rejected} = Market.get_conditional_order(investor, order.id)
    assert rejected.status == "rejected"
    assert rejected.rejection_reason == "insufficient_inventory"
    assert Repo.aggregate(Purchase, :count) == 1
  end

  test "insufficient funds rejects without partial execution" do
    market = create_tradable_market!(nil)
    investor = actor_for(market.investor)

    {:ok, order} =
      create_order(
        market,
        investor,
        100,
        Decimal.add(market.quote.unit_price, Decimal.new("5.00"))
      )

    assert :ok = OrderEvaluation.recover()

    assert {:ok, rejected} = Market.get_conditional_order(investor, order.id)
    assert rejected.status == "rejected"
    assert rejected.rejection_reason == "insufficient_funds"
    assert Repo.aggregate(Purchase, :count) == 0
  end

  test "concurrent evaluations create one purchase and one debit" do
    market = create_tradable_market!("1000.00")
    investor = actor_for(market.investor)
    {:ok, before_balance} = Market.credit_balance(investor)

    before_inventory =
      Repo.get_by!(Holding, player_id: market.player.id, user_id: market.admin.id)

    {:ok, order} = create_order(market, investor, 2, market.quote.unit_price)

    results = concurrent(fn -> Market.evaluate_conditional_order(order.id) end)

    assert Enum.all?(results, fn
             {:ok, %{status: "executed"}} -> true
             _ -> false
           end)

    assert Repo.aggregate(Purchase, :count) == 1
    assert {:ok, after_balance} = Market.credit_balance(investor)

    expected_debit = Decimal.mult(market.quote.unit_price, 2) |> Decimal.round(2)

    assert Decimal.equal?(Decimal.sub(before_balance, after_balance), expected_debit)
    after_inventory = Repo.get_by!(Holding, player_id: market.player.id, user_id: market.admin.id)
    assert after_inventory.quantity == before_inventory.quantity - 2
  end

  test "cancellation racing evaluation leaves one consistent terminal outcome" do
    market = create_tradable_market!("1000.00")
    investor = actor_for(market.investor)
    {:ok, order} = create_order(market, investor, 2, market.quote.unit_price)

    [evaluation, cancellation] =
      concurrent([
        fn -> Market.evaluate_conditional_order(order.id) end,
        fn -> Market.cancel_conditional_order(investor, order.id) end
      ])

    assert match?({:ok, %{status: status}} when status in ["executed", "cancelled"], evaluation)
    assert match?({:ok, %{status: status}} when status in ["executed", "cancelled"], cancellation)

    assert {:ok, final} = Market.get_conditional_order(investor, order.id)

    if final.status == "executed" do
      assert Repo.aggregate(Purchase, :count) == 1
      assert final.execution.purchase_id
    else
      assert final.status == "cancelled"
      assert Repo.aggregate(Purchase, :count) == 0
      assert final.execution == nil
    end
  end

  defp concurrent(fun) when is_function(fun, 0), do: concurrent([fun, fun])

  defp concurrent(functions) when is_list(functions) do
    parent = self()

    tasks =
      Enum.map(functions, fn fun ->
        Task.async(fn ->
          send(parent, :ready)
          receive do: (:go -> fun.())
        end)
      end)

    assert_receive :ready
    assert_receive :ready
    Enum.each(tasks, &send(&1.pid, :go))
    Enum.map(tasks, &Task.await(&1, 10_000))
  end

  defp create_order(market, investor, quantity, maximum_unit_price, ttl_seconds \\ 3600) do
    expires_at =
      DateTime.add(DateTime.utc_now(), ttl_seconds, :second) |> DateTime.truncate(:microsecond)

    Market.create_conditional_order(investor, %{
      player_id: market.player.id,
      quantity: quantity,
      maximum_unit_price: maximum_unit_price,
      expires_at: expires_at
    })
  end
end

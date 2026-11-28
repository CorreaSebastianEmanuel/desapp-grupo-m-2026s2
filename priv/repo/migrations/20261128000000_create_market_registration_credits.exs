defmodule FootballMarket.Repo.Migrations.CreateMarketRegistrationCredits do
  use Ecto.Migration

  def up do
    create table(:market_registration_credits, primary_key: false) do
      add :user_id, references(:users, type: :uuid, on_delete: :restrict), primary_key: true
      add :amount, :decimal, null: false
      timestamps(type: :utc_datetime_usec, updated_at: false)
    end

    create constraint(:market_registration_credits, :registration_credit_positive,
             check: "amount > 0 AND amount < 'Infinity'::numeric AND amount = round(amount, 2)"
           )

    schema = "\"#{prefix() || "public"}\""

    execute("""
    CREATE TRIGGER market_history_immutable BEFORE UPDATE OR DELETE ON #{schema}.market_registration_credits
    FOR EACH ROW EXECUTE FUNCTION #{schema}.market_immutable()
    """)

    execute("""
    CREATE TRIGGER market_no_truncate BEFORE TRUNCATE ON #{schema}.market_registration_credits
    FOR EACH STATEMENT EXECUTE FUNCTION #{schema}.market_immutable()
    """)
  end

  def down do
    drop table(:market_registration_credits)
  end
end

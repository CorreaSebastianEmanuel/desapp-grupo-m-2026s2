defmodule FootballMarket.Repo.Migrations.CreateLeagueSearchCounts do
  use Ecto.Migration

  def change do
    create table(:league_search_counts, primary_key: false) do
      add :day, :date, primary_key: true
      add :league_id, references(:leagues, type: :uuid, on_delete: :delete_all), primary_key: true
      add :searches, :bigint, null: false
    end
  end
end

defmodule Carlos.Repo.Migrations.CreateLeaderboards do
  use Ecto.Migration

  def change do
    create table(:leaderboards) do
      add :season, :integer, null: false
      add :season_type, :integer, null: false
      add :week, :integer, null: false
      add :channel_id, :integer
      add :message_id, :integer
      # Comma-separated ids of the games already final when it was posted.
      add :final_game_ids, :string, null: false, default: ""

      timestamps(type: :utc_datetime)
    end

    create unique_index(:leaderboards, [:season, :season_type, :week])
  end
end

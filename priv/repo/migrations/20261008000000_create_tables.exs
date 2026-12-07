defmodule Carlos.Repo.Migrations.CreateTables do
  use Ecto.Migration

  def change do
    create table(:games, primary_key: false) do
      # ESPN event id
      add :id, :string, primary_key: true
      add :season, :integer, null: false
      add :season_type, :integer, null: false
      add :week, :integer, null: false
      add :kickoff, :utc_datetime, null: false
      add :away, :string, null: false
      add :home, :string, null: false
      add :away_score, :integer
      add :home_score, :integer
      # "pre" | "in" | "post"
      add :state, :string, null: false
      # team abbreviation, "TIE", or nil until final
      add :winner, :string

      timestamps(type: :utc_datetime)
    end

    create index(:games, [:season, :season_type, :week])

    create table(:picks) do
      add :user_id, :integer, null: false
      add :game_id, references(:games, type: :string), null: false
      add :team, :string, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:picks, [:user_id, :game_id])

    create table(:recaps) do
      add :season, :integer, null: false
      add :season_type, :integer, null: false
      add :week, :integer, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:recaps, [:season, :season_type, :week])
  end
end

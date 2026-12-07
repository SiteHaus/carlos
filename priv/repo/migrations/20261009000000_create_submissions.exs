defmodule Carlos.Repo.Migrations.CreateSubmissions do
  use Ecto.Migration

  def change do
    create table(:submissions) do
      add :user_id, :integer, null: false
      add :season, :integer, null: false
      add :season_type, :integer, null: false
      add :week, :integer, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:submissions, [:user_id, :season, :season_type, :week])
  end
end

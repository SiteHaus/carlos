defmodule Carlos.Repo.Migrations.CreateLateEntries do
  use Ecto.Migration

  def change do
    create table(:late_entries) do
      add :user_id, :integer, null: false
      add :season, :integer, null: false
      add :season_type, :integer, null: false
      add :week, :integer, null: false

      timestamps(type: :utc_datetime)
    end

    create unique_index(:late_entries, [:user_id, :season, :season_type, :week])
  end
end

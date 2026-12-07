defmodule Carlos.Repo.Migrations.AddTeamNames do
  use Ecto.Migration

  def change do
    alter table(:games) do
      # Team nicknames, e.g. "Eagles"
      add :away_name, :string
      add :home_name, :string
    end
  end
end

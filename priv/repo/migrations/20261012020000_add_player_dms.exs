defmodule Carlos.Repo.Migrations.AddPlayerDms do
  use Ecto.Migration

  # Columns for a weekly-DM feature that has since been removed. Kept so
  # existing databases and fresh ones end up with the same schema.
  def up do
    alter table(:players) do
      add :dm_opt_out, :boolean, null: false, default: false
      add :next_dm_at, :utc_datetime
    end
  end

  def down do
    alter table(:players) do
      remove :dm_opt_out
      remove :next_dm_at
    end
  end
end

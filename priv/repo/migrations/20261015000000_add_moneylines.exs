defmodule Carlos.Repo.Migrations.AddMoneylines do
  use Ecto.Migration

  def change do
    alter table(:games) do
      # DraftKings moneylines from ESPN. Current until the week locks, then the closing line.
      add :away_ml, :integer
      add :home_ml, :integer
      add :away_ml_open, :integer
      add :home_ml_open, :integer
      # Set once the poller has checked a final game for an underdog announcement.
      add :payout_announced, :boolean, default: false, null: false
    end
  end
end

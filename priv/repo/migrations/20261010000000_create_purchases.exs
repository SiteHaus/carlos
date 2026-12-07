defmodule Carlos.Repo.Migrations.CreatePurchases do
  use Ecto.Migration

  def change do
    # GRMP shop purchases. Balances are derived (picks earned minus purchases),
    # so this is the only economy table.
    create table(:purchases) do
      add :user_id, :integer, null: false
      add :item_id, :string, null: false
      add :price, :integer, null: false
      # What came out of a loot crate
      add :note, :string
      # The public "bought" line, cleared by the next recap
      add :channel_id, :integer
      add :message_id, :integer

      timestamps(type: :utc_datetime)
    end

    create index(:purchases, [:user_id])
  end
end

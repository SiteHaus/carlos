defmodule Carlos.Repo.Migrations.AddItemSerials do
  use Ecto.Migration

  def up do
    # Each copy of an item is numbered in the order it was pulled: Dead Cat #1, #2...
    alter table(:owned_items) do
      add :serial, :integer
    end

    flush()

    # Number the items people already own, oldest first.
    execute("""
    UPDATE owned_items SET serial = (
      SELECT COUNT(*) FROM owned_items o2
      WHERE o2.item_id = owned_items.item_id AND o2.id <= owned_items.id
    )
    """)

    # Chest opens are purchases with note "chest:<id>"; this finds a user's
    # recent ones fast (pity timer, Angel Chest lock).
    create index(:purchases, [:user_id, :note])
  end

  def down do
    drop index(:purchases, [:user_id, :note])

    alter table(:owned_items) do
      remove :serial
    end
  end
end

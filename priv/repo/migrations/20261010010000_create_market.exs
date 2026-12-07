defmodule Carlos.Repo.Migrations.CreateMarket do
  use Ecto.Migration

  def change do
    # Items people own. Shop buys and D6 rolls create them; market sales move them.
    create table(:owned_items) do
      add :user_id, :integer, null: false
      add :item_id, :string, null: false

      timestamps(type: :utc_datetime)
    end

    create index(:owned_items, [:user_id])
    create index(:owned_items, [:item_id])

    # Player market. status: "open", "sold" or "cancelled".
    create table(:listings) do
      add :owned_item_id, references(:owned_items), null: false
      add :seller_id, :integer, null: false
      add :buyer_id, :integer
      add :price, :integer, null: false
      add :status, :string, null: false, default: "open"

      timestamps(type: :utc_datetime)
    end

    # An item can only be up for sale once at a time.
    create unique_index(:listings, [:owned_item_id],
             where: "status = 'open'",
             name: :listings_one_open_per_item
           )

    # Public one-liners (purchases, listings, sales), cleared by the next recap.
    create table(:public_lines) do
      add :channel_id, :integer, null: false
      add :message_id, :integer, null: false

      timestamps(type: :utc_datetime)
    end
  end
end

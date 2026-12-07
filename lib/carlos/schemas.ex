defmodule Carlos.Game do
  use Ecto.Schema

  @primary_key {:id, :string, autogenerate: false}
  schema "games" do
    field :season, :integer
    field :season_type, :integer
    field :week, :integer
    field :kickoff, :utc_datetime
    field :away, :string
    field :home, :string
    field :away_name, :string
    field :home_name, :string
    field :away_score, :integer
    field :home_score, :integer
    field :state, :string
    field :winner, :string

    timestamps type: :utc_datetime
  end
end

defmodule Carlos.Pick do
  use Ecto.Schema

  schema "picks" do
    field :user_id, :integer
    field :game_id, :string
    field :team, :string

    timestamps type: :utc_datetime
  end
end

defmodule Carlos.Recap do
  use Ecto.Schema

  schema "recaps" do
    field :season, :integer
    field :season_type, :integer
    field :week, :integer
    field :channel_id, :integer
    field :message_id, :integer

    timestamps type: :utc_datetime
  end
end

defmodule Carlos.Submission do
  use Ecto.Schema

  schema "submissions" do
    field :user_id, :integer
    field :season, :integer
    field :season_type, :integer
    field :week, :integer
    field :announce_channel_id, :integer
    field :announce_message_id, :integer

    timestamps(type: :utc_datetime)
  end
end

defmodule Carlos.Player do
  use Ecto.Schema

  @primary_key {:user_id, :integer, autogenerate: false}
  schema "players" do
    field :name, :string
    field :yap_opt_in, :boolean, default: false
    field :yap_backfilled_at, :utc_datetime
    field :yap_optin_channel_id, :integer
    field :yap_optin_message_id, :integer

    timestamps(type: :utc_datetime)
  end
end

defmodule Carlos.YapMessage do
  use Ecto.Schema

  @primary_key {:id, :integer, autogenerate: false}
  schema "yap_messages" do
    field :user_id, :integer
    field :channel_id, :integer
    field :content, :string
    field :sent_at, :utc_datetime
  end
end

defmodule Carlos.YapBackfillProgress do
  use Ecto.Schema

  schema "yap_backfill_progress" do
    field :user_id, :integer
    field :channel_id, :integer
    field :before_id, :integer
    field :done, :boolean, default: false
  end
end

defmodule Carlos.BoardMessage do
  use Ecto.Schema

  schema "board_messages" do
    field :season, :integer
    field :season_type, :integer
    field :week, :integer
    field :position, :integer
    field :channel_id, :integer
    field :message_id, :integer

    timestamps(type: :utc_datetime)
  end
end

defmodule Carlos.LateEntry do
  # A player let in after the week locked: games that haven't kicked off reopen for them.
  use Ecto.Schema

  schema "late_entries" do
    field :user_id, :integer
    field :season, :integer
    field :season_type, :integer
    field :week, :integer

    timestamps(type: :utc_datetime)
  end
end

defmodule Carlos.Leaderboard do
  # The week's latest after-game leaderboard post; each new one replaces it.
  use Ecto.Schema

  schema "leaderboards" do
    field :season, :integer
    field :season_type, :integer
    field :week, :integer
    field :channel_id, :integer
    field :message_id, :integer
    field :final_game_ids, :string, default: ""

    timestamps(type: :utc_datetime)
  end
end

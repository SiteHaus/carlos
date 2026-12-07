defmodule Carlos.Picks do
  @moduledoc """
  Core game/pick logic. A "week" is the tuple `{season, season_type, week}`
  (season_type: 1 pre, 2 regular, 3 post), since playoff weeks restart at 1.
  """
  import Ecto.Query

  alias Carlos.{
    BoardMessage,
    Game,
    LateEntry,
    Leaderboard,
    Pick,
    Player,
    Recap,
    Repo,
    Submission
  }

  ## Games

  def upsert_games(attrs) do
    excluded = Application.get_env(:carlos, :excluded_games, [])
    stamp = DateTime.utc_now(:second)

    rows =
      for game <- attrs, game.id not in excluded do
        Map.merge(game, %{inserted_at: stamp, updated_at: stamp})
      end

    Repo.insert_all(Game, rows,
      on_conflict: {:replace_all_except, [:id, :inserted_at]},
      conflict_target: :id
    )

    :ok
  end

  @doc "The latest week we know about (ESPN flips to the next week early in the week)."
  def current_week do
    Game
    |> order_by(desc: :kickoff)
    |> limit(1)
    |> select([g], {g.season, g.season_type, g.week})
    |> Repo.one()
  end

  @doc """
  The week after the current one, once every current game is final. ESPN's
  default scoreboard can stay on a finished week until Wednesday; fetching the
  next week by number opens picks right after Monday night. Regular season only.
  """
  def next_week_to_open do
    with {season, 2, week} when week < 18 <- current_week(),
         games when games != [] <- games({season, 2, week}),
         # "post" rather than a winner, so a cancelled game doesn't hold it up.
         true <- Enum.all?(games, &(&1.state == "post")) do
      {season, 2, week + 1}
    else
      _ -> nil
    end
  end

  def games({season, type, week}) do
    Game
    |> where(season: ^season, season_type: ^type, week: ^week)
    |> order_by([:kickoff, :id])
    |> Repo.all()
  end

  def games_by_ids(ids) do
    Game |> where([g], g.id in ^ids) |> order_by([:kickoff, :id]) |> Repo.all()
  end

  @doc "The whole week locks at its first kickoff."
  def lock_at({season, type, week}) do
    Game
    |> where(season: ^season, season_type: ^type, week: ^week)
    |> select([g], min(g.kickoff))
    |> Repo.one()
  end

  @doc """
  True once the week's first game has kicked off, or once any game has left
  "pre" (so a first game postponed after it started can't move the lock later
  and reopen picks). The dev late-picks switch overrides it.
  """
  def closed?(week, now \\ DateTime.utc_now()) do
    case lock_at(week) do
      nil ->
        true

      lock ->
        (DateTime.compare(now, lock) != :lt or started?(week, now)) and
          not late_picks_allowed?()
    end
  end

  # A game that's live, or over (or postponed/cancelled) after its kickoff
  # time. A game postponed days ahead is also "post", but locks nothing.
  defp started?({season, type, week}, now) do
    Game
    |> where(season: ^season, season_type: ^type, week: ^week)
    |> where([g], g.state == "in" or (g.state == "post" and g.kickoff <= ^now))
    |> Repo.exists?()
  end

  defp late_picks_allowed?, do: Application.get_env(:carlos, :allow_late_picks, false)

  @doc """
  Let one player in after the week locked: games that haven't kicked off
  reopen for them, each locking at its own kickoff.
  """
  def unlock(user_id, {season, type, num}) do
    Repo.insert!(%LateEntry{user_id: user_id, season: season, season_type: type, week: num},
      on_conflict: :nothing,
      conflict_target: [:user_id, :season, :season_type, :week]
    )
  end

  def late_entry?(user_id, {season, type, num}) do
    LateEntry
    |> where(user_id: ^user_id, season: ^season, season_type: ^type, week: ^num)
    |> Repo.exists?()
  end

  @doc "Whether this user's pick on this game is locked."
  def pick_locked?(user_id, %Game{} = game, now \\ DateTime.utc_now()) do
    week = {game.season, game.season_type, game.week}

    closed?(week, now) and
      not (late_entry?(user_id, week) and DateTime.compare(now, game.kickoff) == :lt)
  end

  @doc "Weeks (other than `current`) that still have unfinished games and need re-syncing."
  def stale_weeks(current) do
    Game
    |> where([g], g.state != "post")
    |> distinct(true)
    |> select([g], {g.season, g.season_type, g.week})
    |> Repo.all()
    |> List.delete(current)
  end

  ## Picks

  @doc "Save or change a pick. Allowed until the week locks, even after submitting."
  def make_pick(user_id, game_id, team, now \\ DateTime.utc_now()) do
    with %Game{} = game <- Repo.get(Game, game_id) || {:error, :unknown_game},
         true <- team in [game.away, game.home] || {:error, :bad_team},
         false <- pick_locked?(user_id, game, now) && {:error, :locked} do
      Repo.insert!(%Pick{user_id: user_id, game_id: game_id, team: team},
        on_conflict: [set: [team: team, updated_at: DateTime.utc_now(:second)]],
        conflict_target: [:user_id, :game_id]
      )

      {:ok, game}
    end
  end

  ## Submissions

  @doc "Marks a user's picks as in for the week. Every game must be picked first."
  def submit(user_id, {season, type, num} = week, now \\ DateTime.utc_now()) do
    games = games(week)
    picked = user_picks(user_id, Enum.map(games, & &1.id))
    # Late entries only need the games still open to them.
    missing =
      Enum.count(games, &(not Map.has_key?(picked, &1.id) and not pick_locked?(user_id, &1, now)))

    cond do
      closed?(week, now) and not late_entry?(user_id, week) ->
        {:error, :locked}

      submitted?(user_id, week) ->
        {:error, :submitted}

      missing > 0 ->
        {:error, {:missing, missing}}

      true ->
        {:ok,
         Repo.insert!(%Submission{user_id: user_id, season: season, season_type: type, week: num})}
    end
  end

  def submission(user_id, {season, type, num}) do
    Repo.get_by(Submission, user_id: user_id, season: season, season_type: type, week: num)
  end

  def submitted?(user_id, week), do: submission(user_id, week) != nil

  @doc "Remember the public lock-in message so a recap can clear it."
  def put_announcement(%Submission{} = submission, channel_id, message_id) do
    submission
    |> Ecto.Changeset.change(announce_channel_id: channel_id, announce_message_id: message_id)
    |> Repo.update!()
  end

  @doc "Map of game_id => picked team for one user."
  def user_picks(user_id, game_ids) do
    Pick
    |> where([p], p.user_id == ^user_id and p.game_id in ^game_ids)
    |> select([p], {p.game_id, p.team})
    |> Repo.all()
    |> Map.new()
  end

  ## Records

  @doc """
  W-L-T per user over graded games, best first. Scope is `{:season, year}`
  or a week tuple. Only picks from players who submitted that week count.
  """
  def records(scope) do
    Pick
    |> join(:inner, [p], g in Game, on: g.id == p.game_id and not is_nil(g.winner))
    |> join(:inner, [p, g], s in Submission,
      on:
        s.user_id == p.user_id and s.season == g.season and s.season_type == g.season_type and
          s.week == g.week
    )
    |> scope_filter(scope)
    |> select([p, g], {p.user_id, p.team, g.winner})
    |> Repo.all()
    |> Enum.group_by(&elem(&1, 0))
    |> Enum.map(fn {user_id, rows} ->
      Enum.reduce(rows, %{user_id: user_id, w: 0, l: 0, t: 0}, fn
        {_, _, "TIE"}, acc -> Map.update!(acc, :t, &(&1 + 1))
        {_, team, team}, acc -> Map.update!(acc, :w, &(&1 + 1))
        _, acc -> Map.update!(acc, :l, &(&1 + 1))
      end)
    end)
    |> Enum.sort_by(&{-&1.w, &1.l, &1.user_id})
  end

  defp scope_filter(query, {:season, year}), do: where(query, [_p, g], g.season == ^year)

  defp scope_filter(query, {season, type, week}) do
    where(query, [_p, g], g.season == ^season and g.season_type == ^type and g.week == ^week)
  end

  ## Recaps

  @doc "Fully-final weeks that haven't had a recap posted yet."
  def weeks_needing_recap do
    recapped =
      Recap |> select([r], {r.season, r.season_type, r.week}) |> Repo.all() |> MapSet.new()

    finished_weeks()
    |> Enum.reject(&MapSet.member?(recapped, &1))
    |> Enum.sort()
  end

  # Weeks where every game is final.
  defp finished_weeks do
    Game
    |> group_by([g], [g.season, g.season_type, g.week])
    |> having([g], fragment("SUM(CASE WHEN ? != 'post' THEN 1 ELSE 0 END) = 0", g.state))
    |> select([g], {g.season, g.season_type, g.week})
    |> Repo.all()
  end

  @doc "Whoever got the most picks right that week (everyone tied, on a tie)."
  def week_winners(week) do
    case records(week) do
      [] -> []
      [best | _] = records -> records |> Enum.filter(&(&1.w == best.w)) |> Enum.map(& &1.user_id)
    end
  end

  @doc """
  Season standings: a point for each finished week you won, ties sharing the
  point, with total correct picks as the tiebreaker.
  """
  def standings(season) do
    points = week_points(fn {s, _, _} -> s == season end)

    {:season, season}
    |> records()
    |> Enum.map(&Map.put(&1, :pts, Map.get(points, &1.user_id, 0)))
    |> Enum.sort_by(&{-&1.pts, -&1.w, &1.l, &1.user_id})
  end

  @doc "Finished weeks this player won (or tied for), across all seasons."
  def weeks_won(user_id), do: Map.get(week_points(fn _ -> true end), user_id, 0)

  # user_id => weeks won, over finished weeks matching `keep?`
  defp week_points(keep?) do
    for week <- finished_weeks(), keep?.(week), user_id <- week_winners(week), reduce: %{} do
      acc -> Map.update(acc, user_id, 1, &(&1 + 1))
    end
  end

  def mark_recapped({season, type, week}, channel_id \\ nil, message_id \\ nil) do
    Repo.insert!(%Recap{
      season: season,
      season_type: type,
      week: week,
      channel_id: channel_id,
      message_id: message_id
    })
  end

  @doc "Store the week's recap message again (after `forget_messages/1` cleared every recap's ids)."
  def put_recap_message({season, type, week}, channel_id, message_id) do
    Recap
    |> where(season: ^season, season_type: ^type, week: ^week)
    |> Repo.update_all(set: [channel_id: channel_id, message_id: message_id])
  end

  ## Channel cleanup

  @doc """
  Public messages a new recap makes obsolete: the week's lock-in lines, its
  picks board, the mid-week leaderboard, and older recaps.
  """
  def obsolete_messages(week) do
    recaps =
      Recap
      |> where([r], not is_nil(r.message_id))
      |> select([r], {r.channel_id, r.message_id})
      |> Repo.all()

    leaderboard =
      case leaderboard(week) do
        %Leaderboard{message_id: id, channel_id: ch} when id != nil -> [{ch, id}]
        _ -> []
      end

    announcements(week) ++ board(week) ++ leaderboard ++ recaps
  end

  ## Leaderboards

  def leaderboard({season, type, week}) do
    Repo.get_by(Leaderboard, season: season, season_type: type, week: week)
  end

  @doc "Ids of games already covered by the week's leaderboard."
  def leaderboard_finals(week) do
    case leaderboard(week) do
      nil -> []
      %{final_game_ids: ""} -> []
      %{final_game_ids: ids} -> String.split(ids, ",")
    end
  end

  def put_leaderboard({season, type, week}, channel_id, message_id, final_game_ids) do
    Repo.insert!(
      %Leaderboard{
        season: season,
        season_type: type,
        week: week,
        channel_id: channel_id,
        message_id: message_id,
        final_game_ids: Enum.join(final_game_ids, ",")
      },
      on_conflict: {:replace, [:channel_id, :message_id, :final_game_ids, :updated_at]},
      conflict_target: [:season, :season_type, :week]
    )
  end

  @doc "The week's lock-in messages as {channel_id, message_id}."
  def announcements({season, type, week}) do
    Submission
    |> where(season: ^season, season_type: ^type, week: ^week)
    |> where([s], not is_nil(s.announce_message_id))
    |> order_by([s], s.inserted_at)
    |> select([s], {s.announce_channel_id, s.announce_message_id})
    |> Repo.all()
  end

  @doc "Forget message ids once deleted, so cleanup never retries them."
  def forget_messages({season, type, week}) do
    Submission
    |> where(season: ^season, season_type: ^type, week: ^week)
    |> Repo.update_all(set: [announce_channel_id: nil, announce_message_id: nil])

    BoardMessage |> where(season: ^season, season_type: ^type, week: ^week) |> Repo.delete_all()
    Leaderboard |> where(season: ^season, season_type: ^type, week: ^week) |> Repo.delete_all()
    Repo.update_all(Recap, set: [channel_id: nil, message_id: nil])
  end

  ## Picks board

  @doc "The week's board messages as [{channel_id, message_id}], top to bottom."
  def board({season, type, week}) do
    BoardMessage
    |> where(season: ^season, season_type: ^type, week: ^week)
    |> order_by([b], b.position)
    |> select([b], {b.channel_id, b.message_id})
    |> Repo.all()
  end

  @doc "Replace the stored board with these messages, given top to bottom."
  def put_board({season, type, week}, messages) do
    now = DateTime.utc_now(:second)

    Repo.transaction(fn ->
      BoardMessage |> where(season: ^season, season_type: ^type, week: ^week) |> Repo.delete_all()

      rows =
        for {{channel_id, message_id}, position} <- Enum.with_index(messages) do
          %{
            season: season,
            season_type: type,
            week: week,
            position: position,
            channel_id: channel_id,
            message_id: message_id,
            inserted_at: now,
            updated_at: now
          }
        end

      Repo.insert_all(BoardMessage, rows)
    end)
  end

  @doc "Everyone who has locked in this week, in lock-in order."
  def submitted_users({season, type, week}) do
    Submission
    |> where(season: ^season, season_type: ^type, week: ^week)
    |> order_by([s], s.inserted_at)
    |> select([s], s.user_id)
    |> Repo.all()
  end

  def recapped?({season, type, week}) do
    Recap |> where(season: ^season, season_type: ^type, week: ^week) |> Repo.exists?()
  end

  ## Players

  def remember_player(user_id, name) do
    now = DateTime.utc_now(:second)

    Repo.insert!(%Player{user_id: user_id, name: name, inserted_at: now, updated_at: now},
      on_conflict: [set: [name: name, updated_at: now]],
      conflict_target: :user_id
    )
  end

  def player_names(user_ids) do
    Player
    |> where([p], p.user_id in ^user_ids)
    |> select([p], {p.user_id, p.name})
    |> Repo.all()
    |> Map.new()
  end

  @doc """
  The L Casuals (fewest correct picks) of the latest recapped week, or [] if
  there's no recap yet or everyone tied.
  """
  def last_l_casuals do
    week =
      Recap
      |> order_by(desc: :season, desc: :season_type, desc: :week)
      |> limit(1)
      |> select([r], {r.season, r.season_type, r.week})
      |> Repo.one()

    with {_, _, _} <- week,
         [_, _ | _] = tiers <- Enum.chunk_by(records(week), & &1.w) do
      Enum.map(List.last(tiers), & &1.user_id)
    else
      _ -> []
    end
  end

  @doc "Every pick for the week, grouped as game_id => [{user_id, team}]."
  def week_picks({season, type, week}) do
    Pick
    |> join(:inner, [p], g in Game, on: g.id == p.game_id)
    |> where([_p, g], g.season == ^season and g.season_type == ^type and g.week == ^week)
    |> order_by([p], p.inserted_at)
    |> select([p], {p.game_id, p.user_id, p.team})
    |> Repo.all()
    |> Enum.group_by(&elem(&1, 0), &{elem(&1, 1), elem(&1, 2)})
  end
end

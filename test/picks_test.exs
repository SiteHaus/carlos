defmodule Carlos.PicksTest do
  # SQLite has a single writer, so DB tests run serially.
  use ExUnit.Case, async: false

  alias Carlos.{Picks, Text}

  @week {2026, 2, 5}
  @alice 111
  @bob 222

  setup do
    :ok = Ecto.Adapters.SQL.Sandbox.checkout(Carlos.Repo)

    Picks.upsert_games([
      game("g1", ~U[2026-10-09 00:15:00Z], "TB", "DAL"),
      game("g2", ~U[2026-10-11 17:00:00Z], "PHI", "JAX")
    ])

    :ok
  end

  defp game(id, kickoff, away, home, extra \\ %{}) do
    Map.merge(
      %{
        id: id,
        season: 2026,
        season_type: 2,
        week: 5,
        kickoff: kickoff,
        away: away,
        home: home,
        away_score: nil,
        home_score: nil,
        state: "pre",
        winner: nil
      },
      extra
    )
  end

  defp finish(id, kickoff, away, home, winner) do
    Picks.upsert_games([game(id, kickoff, away, home, %{state: "post", winner: winner})])
  end

  # Marks a player as submitted without the every-game check, for scoring tests.
  defp lock_in(user, {season, type, week}) do
    Carlos.Repo.insert!(%Carlos.Submission{
      user_id: user,
      season: season,
      season_type: type,
      week: week
    })
  end

  @before_lock ~U[2026-10-08 12:00:00Z]
  # g1 (the week's first game) has kicked off, g2 hasn't
  @after_lock ~U[2026-10-09 00:15:00Z]

  test "the whole week locks at the first kickoff" do
    assert Picks.lock_at(@week) == ~U[2026-10-09 00:15:00Z]
    refute Picks.closed?(@week, @before_lock)
    assert Picks.closed?(@week, @after_lock)

    assert {:ok, _} = Picks.make_pick(@alice, "g2", "PHI", @before_lock)
    # g2 hasn't kicked off, but the week's first game has.
    assert {:error, :locked} = Picks.make_pick(@alice, "g2", "JAX", @after_lock)
    assert Picks.user_picks(@alice, ["g1", "g2"]) == %{"g2" => "PHI"}
  end

  test "changing a pick before lock overwrites it" do
    {:ok, _} = Picks.make_pick(@alice, "g1", "TB", @before_lock)
    {:ok, _} = Picks.make_pick(@alice, "g1", "DAL", @before_lock)
    assert Picks.user_picks(@alice, ["g1"]) == %{"g1" => "DAL"}
  end

  test "submitting requires every game picked; picks stay editable until lock" do
    {:ok, _} = Picks.make_pick(@alice, "g1", "TB", @before_lock)
    assert {:error, {:missing, 1}} = Picks.submit(@alice, @week, @before_lock)

    {:ok, _} = Picks.make_pick(@alice, "g2", "PHI", @before_lock)
    assert {:ok, _} = Picks.submit(@alice, @week, @before_lock)
    assert Picks.submitted?(@alice, @week)
    refute Picks.submitted?(@bob, @week)
    assert {:error, :submitted} = Picks.submit(@alice, @week, @before_lock)

    assert {:ok, _} = Picks.make_pick(@alice, "g2", "JAX", @before_lock)
    assert {:error, :locked} = Picks.make_pick(@alice, "g2", "PHI", @after_lock)
    assert Picks.user_picks(@alice, ["g2"]) == %{"g2" => "JAX"}
  end

  test "lock-in is a one-liner; the board only shows locked-in picks" do
    assert [%{type: 10, content: "<@111> locked in their Week 5 picks"}] =
             Text.locked_in(@alice, @week)

    for user <- [@alice, @bob] do
      {:ok, _} = Picks.make_pick(user, "g1", "TB", @before_lock)
      {:ok, _} = Picks.make_pick(user, "g2", "JAX", @before_lock)
    end

    {:ok, _} = Picks.submit(@alice, @week, @before_lock)
    assert Picks.submitted_users(@week) == [@alice]

    [card] = Text.board_cards(@week, %{@alice => "alice ✦", @bob => "bob"})
    board = card_text(card)
    assert board =~ "### Week 5 picks"
    assert board =~ "**TB @ DAL**  <t:"
    assert board =~ "TB: alice\nDAL: nobody"
    assert board =~ "JAX: alice"
    refute board =~ "bob"
  end

  test "a big league's board splits across messages instead of overflowing" do
    users = Enum.to_list(1..300)

    for user <- users do
      Picks.remember_player(user, "player#{user}")
      {:ok, _} = Picks.make_pick(user, "g1", "TB", @before_lock)
      {:ok, _} = Picks.make_pick(user, "g2", "JAX", @before_lock)
      {:ok, _} = Picks.submit(user, @week, @before_lock)
    end

    cards = Text.board_cards(@week, Picks.player_names(users))
    assert length(cards) == 2
    for card <- cards, do: assert(String.length(card_text(card)) <= 4000)
  end

  test "can't submit after the week locks" do
    {:ok, _} = Picks.make_pick(@alice, "g1", "TB", @before_lock)
    {:ok, _} = Picks.make_pick(@alice, "g2", "PHI", @before_lock)
    assert {:error, :locked} = Picks.submit(@alice, @week, @after_lock)
  end

  test "an unlocked late player can pick games that haven't kicked off" do
    between = ~U[2026-10-10 12:00:00Z]

    assert {:error, :locked} = Picks.make_pick(@alice, "g2", "PHI", between)
    Picks.unlock(@alice, @week)
    Picks.unlock(@alice, @week)

    assert {:error, :locked} = Picks.make_pick(@alice, "g1", "TB", between)
    assert {:ok, _} = Picks.make_pick(@alice, "g2", "PHI", between)
    # g1 already kicked off, so it doesn't count as missing.
    assert {:ok, _} = Picks.submit(@alice, @week, between)

    assert {:error, :locked} = Picks.make_pick(@alice, "g2", "JAX", ~U[2026-10-11 17:00:00Z])
    assert {:error, :locked} = Picks.make_pick(@bob, "g2", "JAX", between)
    assert Text.late_nudge(@week) =~ "your week 5 picks yet... let's uh get on that yeah?"
  end

  test "excluded games are never stored" do
    previous = Application.get_env(:carlos, :excluded_games)
    Application.put_env(:carlos, :excluded_games, ["g9"])
    on_exit(fn -> Application.put_env(:carlos, :excluded_games, previous) end)

    Picks.upsert_games([game("g9", ~U[2026-10-08 00:15:00Z], "KC", "BUF")])
    assert Enum.map(Picks.games(@week), & &1.id) == ["g1", "g2"]
  end

  test "rejects teams not in the game and unknown games" do
    assert {:error, :bad_team} = Picks.make_pick(@alice, "g1", "KC", @before_lock)
    assert {:error, :unknown_game} = Picks.make_pick(@alice, "nope", "KC", @before_lock)
  end

  test "records count only graded games, ties separately" do
    for {user, t1, t2} <- [{@alice, "TB", "PHI"}, {@bob, "DAL", "JAX"}] do
      {:ok, _} = Picks.make_pick(user, "g1", t1, @before_lock)
      {:ok, _} = Picks.make_pick(user, "g2", t2, @before_lock)
      lock_in(user, @week)
    end

    finish("g1", ~U[2026-10-09 00:15:00Z], "TB", "DAL", "TB")
    assert [%{user_id: @alice, w: 1, l: 0}, %{user_id: @bob, w: 0, l: 1}] = Picks.records(@week)

    finish("g2", ~U[2026-10-11 17:00:00Z], "PHI", "JAX", "TIE")
    assert [%{w: 1, l: 0, t: 1}, %{w: 0, l: 1, t: 1}] = Picks.records({:season, 2026})
  end

  test "a week needs a recap once every game is final, and only once" do
    assert Picks.weeks_needing_recap() == []
    {:ok, _} = Picks.make_pick(@alice, "g1", "TB", @before_lock)
    lock_in(@alice, @week)

    finish("g1", ~U[2026-10-09 00:15:00Z], "TB", "DAL", "TB")
    assert Picks.weeks_needing_recap() == []

    finish("g2", ~U[2026-10-11 17:00:00Z], "PHI", "JAX", "PHI")
    assert Picks.weeks_needing_recap() == [@week]

    recap = card_text(Text.recap_card(@week))
    assert recap =~ "Week 5 recap"
    assert recap =~ "True ball knower: <@111> (1-0), +1 pt"
    assert recap =~ "2026 standings"

    Picks.mark_recapped(@week)
    assert Picks.weeks_needing_recap() == []
  end

  test "mid-week leaderboard ranks locked-in players; the recap crowns a runner-up" do
    carol = 333

    for {user, picks} <- [
          {@alice, [{"g1", "TB"}, {"g2", "PHI"}]},
          {@bob, [{"g1", "TB"}, {"g2", "JAX"}]},
          {carol, [{"g1", "DAL"}, {"g2", "JAX"}]}
        ] do
      for {g, team} <- picks, do: {:ok, _} = Picks.make_pick(user, g, team, @before_lock)
      {:ok, _} = Picks.submit(user, @week, @before_lock)
    end

    g1 =
      game("g1", @after_lock, "TB", "DAL", %{
        state: "post",
        winner: "DAL",
        away_score: 10,
        home_score: 17
      })

    Picks.upsert_games([g1])
    [g1 | _] = Picks.games(@week)

    text = card_text(Text.leaderboard_card(@week, [g1], %{@alice => "alice"}))
    assert text =~ "### Week 5 leaderboard\n-# Final: DAL 17, TB 10, 1 of 3 got it"
    assert text =~ "**1-0**  <@333>\n**0-1**  alice, <@222>\n-# 1 game left"

    Picks.put_leaderboard(@week, 1, 400, ["g1"])
    assert Picks.leaderboard_finals(@week) == ["g1"]

    finish("g2", ~U[2026-10-11 17:00:00Z], "PHI", "JAX", "JAX")
    recap = card_text(Text.recap_card(@week))

    assert recap =~
             "True ball knower: <@333> (2-0), +1 pt\nRunner-up: <@222> (1-1)\nL Casual: <@111> (0-2)"
  end

  test "standings rank by weeks won, ties share the point, total picks break ties" do
    carol = 333
    week6 = {2026, 2, 6}

    Picks.upsert_games([
      game("g3", ~U[2026-10-16 00:15:00Z], "KC", "BUF", %{week: 6}),
      game("g4", ~U[2026-10-18 17:00:00Z], "SF", "SEA", %{week: 6})
    ])

    # Week 5: alice 2-0 wins it. bob and carol 1-1.
    for {user, picks} <- [
          {@alice, [{"g1", "TB"}, {"g2", "PHI"}]},
          {@bob, [{"g1", "TB"}, {"g2", "JAX"}]},
          {carol, [{"g1", "DAL"}, {"g2", "PHI"}]}
        ],
        {game_id, team} <- picks,
        do: {:ok, _} = Picks.make_pick(user, game_id, team, @before_lock)

    for user <- [@alice, @bob, carol], week <- [@week, week6], do: lock_in(user, week)

    # Week 6: bob and carol tie at 2-0, alice 0-2.
    for {user, picks} <- [
          {@alice, [{"g3", "BUF"}, {"g4", "SEA"}]},
          {@bob, [{"g3", "KC"}, {"g4", "SF"}]},
          {carol, [{"g3", "KC"}, {"g4", "SF"}]}
        ],
        {game_id, team} <- picks,
        do: {:ok, _} = Picks.make_pick(user, game_id, team, @before_lock)

    finish("g1", ~U[2026-10-09 00:15:00Z], "TB", "DAL", "TB")
    finish("g2", ~U[2026-10-11 17:00:00Z], "PHI", "JAX", "PHI")

    # Week 6 isn't finished, so only week 5 counts so far.
    assert [%{user_id: @alice, pts: 1} | _] = Picks.standings(2026)

    Picks.upsert_games([
      game("g3", ~U[2026-10-16 00:15:00Z], "KC", "BUF", %{week: 6, state: "post", winner: "KC"}),
      game("g4", ~U[2026-10-18 17:00:00Z], "SF", "SEA", %{week: 6, state: "post", winner: "SF"})
    ])

    assert Picks.week_winners(week6) == [@bob, carol]

    # Everyone has 1 pt; bob and carol are 3-1 on picks, alice 2-2.
    assert [
             %{user_id: @bob, pts: 1, w: 3},
             %{user_id: ^carol, pts: 1, w: 3},
             %{user_id: @alice, pts: 1, w: 2}
           ] = Picks.standings(2026)

    recap = card_text(Text.recap_card(week6))
    assert recap =~ "True ball knowers (tied): <@222> (2-0), <@333> (2-0), +1 pt
L Casual: <@111> (0-2)"
    assert recap =~ "1. <@222>: **1 pt**, 3-1 (.750)"
  end

  test "no recap card for a week nobody picked" do
    finish("g1", ~U[2026-10-09 00:15:00Z], "TB", "DAL", "TB")
    assert Text.recap_card(@week) == nil
  end

  test "week card groups everyone's picks by game, with names and scores" do
    {:ok, _} = Picks.make_pick(@alice, "g1", "TB", @before_lock)
    {:ok, _} = Picks.make_pick(@bob, "g1", "TB", @before_lock)
    for user <- [@alice, @bob], do: lock_in(user, @week)

    Picks.upsert_games([
      game("g1", ~U[2026-10-09 00:15:00Z], "TB", "DAL", %{
        state: "post",
        winner: "TB",
        away_score: 24,
        home_score: 16
      })
    ])

    text = card_text(Text.week_card(@week, %{@alice => "alice"}, @alice, @after_lock))

    # bob has no saved name, so they fall back to a mention
    assert text =~ "alice 1-0, <@222> 1-0"
    assert text =~ "**TB @ DAL**  final, TB 24, DAL 16"
    assert text =~ "TB: **alice, <@222>**"
    assert text =~ "DAL: nobody"
    assert text =~ "JAX: nobody"
  end

  test "a recap makes the week's lock-ins, board and older recaps obsolete, once" do
    {:ok, _} = Picks.make_pick(@alice, "g1", "TB", @before_lock)
    {:ok, _} = Picks.make_pick(@alice, "g2", "PHI", @before_lock)
    {:ok, sub} = Picks.submit(@alice, @week, @before_lock)
    Picks.put_announcement(sub, 1, 100)
    Picks.put_board(@week, [{1, 200}, {1, 201}])
    # Reposting the board replaces the stored one
    Picks.put_board(@week, [{1, 300}])
    Picks.mark_recapped({2026, 2, 4}, 1, 50)
    Picks.put_leaderboard(@week, 1, 400, ["g1"])

    assert Enum.sort(Picks.obsolete_messages(@week)) == [{1, 50}, {1, 100}, {1, 300}, {1, 400}]

    Picks.forget_messages(@week)
    assert Picks.obsolete_messages(@week) == []
    assert Picks.board(@week) == []
  end

  test "player names update on each visit" do
    Picks.remember_player(@alice, "al")
    Picks.remember_player(@alice, "alice")
    assert Picks.player_names([@alice, @bob]) == %{@alice => "alice"}
  end

  defp card_text([%{type: 17, components: components}]) do
    for %{type: 10, content: content} <- components, into: "", do: content <> "\n"
  end

  test "current week is the latest one synced; older unfinished weeks are stale" do
    Picks.upsert_games([
      game("g9", ~U[2026-10-16 00:15:00Z], "KC", "BUF", %{week: 6})
    ])

    assert Picks.current_week() == {2026, 2, 6}
    assert Picks.stale_weeks({2026, 2, 6}) == [@week]
  end

  test "the next week opens once every game of the current week is final" do
    assert Picks.next_week_to_open() == nil

    finish("g1", ~U[2026-10-09 00:15:00Z], "TB", "DAL", "TB")
    assert Picks.next_week_to_open() == nil

    finish("g2", ~U[2026-10-11 17:00:00Z], "PHI", "JAX", "JAX")
    assert Picks.next_week_to_open() == {2026, 2, 6}
  end

  test "a cancelled game doesn't hold up the next week" do
    finish("g1", ~U[2026-10-09 00:15:00Z], "TB", "DAL", "TB")
    Picks.upsert_games([game("g2", ~U[2026-10-11 17:00:00Z], "PHI", "JAX", %{state: "post"})])
    assert Picks.next_week_to_open() == {2026, 2, 6}
  end

  test "a game postponed before kickoff doesn't lock the week" do
    # Postponed on Wednesday: ESPN says "post" (not completed) days before kickoff.
    Picks.upsert_games([game("g2", ~U[2026-10-11 17:00:00Z], "PHI", "JAX", %{state: "post"})])
    refute Picks.closed?(@week, @before_lock)
    assert Picks.closed?(@week, @after_lock)
  end

  test "no next week to fetch after the regular season's last week" do
    Picks.upsert_games([
      game("g18", ~U[2027-01-10 18:00:00Z], "KC", "LV", %{week: 18, state: "post", winner: "KC"})
    ])

    assert Picks.next_week_to_open() == nil
  end

  test "upsert stores a brand-new game without line fields" do
    Picks.upsert_games([game("n1", ~U[2026-10-16 00:15:00Z], "SEA", "DEN")])
    assert Enum.any?(Picks.games(@week), &(&1.id == "n1"))

    Picks.upsert_games([
      game("n1", ~U[2026-10-16 00:15:00Z], "SEA", "DEN", %{
        state: "in",
        away_score: 7,
        home_score: 3
      })
    ])

    assert %{state: "in", away_score: 7, home_score: 3} = Carlos.Repo.get(Carlos.Game, "n1")
  end

  test "the board shows no payouts" do
    {:ok, _} = Picks.make_pick(@alice, "g1", "TB", @before_lock)
    {:ok, _} = Picks.make_pick(@alice, "g2", "PHI", @before_lock)
    {:ok, _} = Picks.submit(@alice, @week, @before_lock)

    board = card_text(hd(Text.board_cards(@week, %{@alice => "alice"})))
    assert board =~ "TB: alice"
    refute board =~ "Pays"
    refute board =~ "GRMP"
  end

  test "the leaderboard has no payouts" do
    for user <- [@alice, @bob] do
      {:ok, _} = Picks.make_pick(user, "g1", "DAL", @before_lock)
      {:ok, _} = Picks.make_pick(user, "g2", "PHI", @before_lock)
      {:ok, _} = Picks.submit(user, @week, @before_lock)
    end

    Picks.upsert_games([
      game("g1", @after_lock, "TB", "DAL", %{
        state: "post",
        winner: "DAL",
        away_score: 10,
        home_score: 17
      })
    ])

    [g1 | _] = Picks.games(@week)
    text = card_text(Text.leaderboard_card(@week, [g1], %{}))
    assert text =~ "-# Final: DAL 17, TB 10, 2 of 2 got it\n"
    refute text =~ "paid"
  end

  test "picks without a submission don't score" do
    for user <- [@alice, @bob] do
      {:ok, _} = Picks.make_pick(user, "g1", "DAL", @before_lock)
      {:ok, _} = Picks.make_pick(user, "g2", "PHI", @before_lock)
    end

    {:ok, _} = Picks.submit(@alice, @week, @before_lock)
    finish("g1", ~U[2026-10-09 00:15:00Z], "TB", "DAL", "DAL")

    assert Enum.map(Picks.records(@week), & &1.user_id) == [@alice]
    assert Enum.map(Picks.records({:season, 2026}), & &1.user_id) == [@alice]
  end

  test "a late entrant's submitted picks score" do
    between = ~U[2026-10-10 12:00:00Z]
    Picks.unlock(@alice, @week)
    {:ok, _} = Picks.make_pick(@alice, "g2", "PHI", between)
    {:ok, _} = Picks.submit(@alice, @week, between)
    finish("g2", ~U[2026-10-11 17:00:00Z], "PHI", "JAX", "PHI")

    assert [%{user_id: @alice, w: 1}] = Picks.records(@week)
  end

  test "the week stays locked once any game has left pre" do
    # g1 postponed after kicking off: lock_at moves to g2's kickoff.
    Picks.upsert_games([game("g1", ~U[2026-10-20 00:00:00Z], "TB", "DAL", %{state: "in"})])
    assert Picks.lock_at(@week) == ~U[2026-10-11 17:00:00Z]
    assert Picks.closed?(@week, @before_lock)
  end

  test "/week before the lock shows only your own picks" do
    for user <- [@alice, @bob] do
      {:ok, _} = Picks.make_pick(user, "g1", "TB", @before_lock)
      {:ok, _} = Picks.make_pick(user, "g2", "JAX", @before_lock)
    end

    {:ok, _} = Picks.submit(@bob, @week, @before_lock)
    names = %{@alice => "alice", @bob => "bob"}
    text = card_text(Text.week_card(@week, names, @alice, @before_lock))

    assert text =~ "TB: alice"
    refute text =~ "bob"
    assert text =~ "Only your picks show until"
  end

  test "/week after the lock shows submitted players only" do
    for user <- [@alice, @bob] do
      {:ok, _} = Picks.make_pick(user, "g1", "TB", @before_lock)
      {:ok, _} = Picks.make_pick(user, "g2", "JAX", @before_lock)
    end

    {:ok, _} = Picks.submit(@alice, @week, @before_lock)
    names = %{@alice => "alice", @bob => "bob"}
    text = card_text(Text.week_card(@week, names, @bob, @after_lock))

    assert text =~ "TB: alice"
    refute text =~ "bob"
    refute text =~ "Only your picks"
  end

  test "put_recap_message keeps the new recap's ids through forget_messages" do
    Picks.mark_recapped(@week, 1, 2)
    Picks.forget_messages(@week)
    Picks.put_recap_message(@week, 1, 2)
    assert {1, 2} in Picks.obsolete_messages({2026, 2, 6})
  end
end

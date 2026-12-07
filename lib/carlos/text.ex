defmodule Carlos.Text do
  @moduledoc "Message formatting shared by commands and the weekly recap."

  alias Carlos.{Picks, TeamLogos}

  # Card accent bars: green for the picks board, gold for recaps, blurple for lookups.
  @card_color 0x57F287
  @recap_color 0xF1C40F
  @standings_color 0x5865F2
  @divider %{type: 14, divider: true}

  def week_label({_season, 1, week}), do: "Preseason Week #{week}"
  def week_label({_season, 3, week}), do: "Playoffs Round #{week}"
  def week_label({_season, _type, week}), do: "Week #{week}"

  @doc "DM to a player who just got a late unlock."
  def late_nudge(week) do
    "hey man heard you haven't locked in your #{String.downcase(week_label(week))} picks yet... " <>
      "let's uh get on that yeah?"
  end

  @doc "Public one-liner posted when someone submits; the board below it has the picks."
  def locked_in(user_id, week) do
    [text("<@#{user_id}> locked in their #{week_label(week)} picks")]
  end

  def standings_card(season) do
    card(@standings_color, [
      text("### #{season} standings"),
      @divider,
      text(standings_table(season))
    ])
  end

  defp standings_table(season) do
    case Picks.standings(season) do
      [] ->
        "No graded picks yet this season."

      rows ->
        rows
        |> Enum.with_index(1)
        |> Enum.map_join("\n", fn {r, i} ->
          "#{i}. #{mention(r)}: **#{r.pts} #{if r.pts == 1, do: "pt", else: "pts"}**, " <>
            "#{record(r)} (#{pct(r)})"
        end)
        |> Kernel.<>("\n-# 1 pt for each week won, most correct picks wins the week")
    end
  end

  @doc "Weekly recap card, or nil if nobody had a graded pick that week."
  def recap_card({season, _, _} = week) do
    case Picks.records(week) do
      [] ->
        nil

      records ->
        # Tiers by correct picks, best first (records come sorted). The top
        # tier is the week's winners (Picks.week_winners), the bottom tier the
        # casuals. League titles, by popular demand.
        tiers = Enum.chunk_by(records, & &1.w)
        runner_up = if length(tiers) >= 3, do: [title("Runner-up", Enum.at(tiers, 1))], else: []
        casual = if length(tiers) >= 2, do: [title("L Casual", List.last(tiers))], else: []

        card(@recap_color, [
          text(
            Enum.join(
              ["### #{week_label(week)} recap", title("True ball knower", hd(tiers)) <> ", +1 pt"] ++
                runner_up ++ casual,
              "\n"
            )
          ),
          @divider,
          text(table(records)),
          @divider,
          text("**#{season} standings**\n" <> standings_table(season))
        ])
    end
  end

  # "Runner-up: <@1> (9-5)", or "Runners-up (tied): <@1> (9-5), <@2> (9-4)"
  defp title(name, [r]), do: "#{name}: #{mention(r)} (#{record(r)})"

  defp title(name, tier) do
    plural = if name == "Runner-up", do: "Runners-up", else: name <> "s"
    "#{plural} (tied): " <> Enum.map_join(tier, ", ", &"#{mention(&1)} (#{record(&1)})")
  end

  @doc """
  Posted when games go final mid-week: the games that just finished, how many
  locked-in players got each right, and the week's leaderboard so far.
  """
  def leaderboard_card(week, finished, names) do
    locked = Picks.submitted_users(week)
    records = Enum.filter(Picks.records(week), &(&1.user_id in locked))
    picks = Map.new(Picks.week_picks(week))
    left = Enum.count(Picks.games(week), &is_nil(&1.winner))

    finals =
      Enum.map_join(finished, "\n", fn g ->
        right =
          Enum.count(Map.get(picks, g.id, []), fn {u, team} ->
            u in locked and team == g.winner
          end)

        "-# Final: #{final_score(g)}, #{right} of #{length(locked)} got it"
      end)

    # One line per record, best first, so ties read as a group: "**5-2**  a, b"
    rows =
      records
      |> Enum.chunk_by(&record/1)
      |> Enum.map_join("\n", fn [r | _] = group ->
        "**#{record(r)}**  " <> Enum.map_join(group, ", ", &player(&1.user_id, names))
      end)

    left = if left == 1, do: "1 game left", else: "#{left} games left"

    card(@standings_color, [
      text("### #{week_label(week)} leaderboard\n" <> finals),
      @divider,
      text(rows <> "\n-# " <> left)
    ])
  end

  # Winner first: "JAX 24, PHI 16".
  defp final_score(%{winner: winner} = g) do
    sides = [{g.away, g.away_score}, {g.home, g.home_score}]
    sides = if winner == g.home, do: Enum.reverse(sides), else: sides
    tie = if winner == "TIE", do: " (tie)", else: ""
    Enum.map_join(sides, ", ", fn {team, score} -> "#{team} #{score}" end) <> tie
  end

  @doc """
  The week's picks for `viewer`, game by game, with live or final scores.
  Before the lock only the viewer's own picks show (no peeking); after it,
  everyone who locked in, like the board. `names` maps user_id => display
  name (mentions are the fallback).
  """
  def week_card(week, names, viewer, now \\ DateTime.utc_now()) do
    {users, status} =
      if Picks.closed?(week, now),
        do: {Picks.submitted_users(week), ""},
        else:
          {[viewer],
           "\n-# Only your picks show until the week locks <t:#{DateTime.to_unix(Picks.lock_at(week))}:R>"}

    {picks, records} = picks_of(week, users)

    # An ephemeral reply is a single message; past ~15 players the first page is all that fits.
    week
    |> picks_cards(@standings_color, names, picks, records, status)
    |> hd()
  end

  # The week's picks and records, limited to `users`.
  defp picks_of(week, users) do
    picks =
      Map.new(Picks.week_picks(week), fn {g, ps} ->
        {g, Enum.filter(ps, &(elem(&1, 0) in users))}
      end)

    {picks, Enum.filter(Picks.records(week), &(&1.user_id in users))}
  end

  # Discord allows 4000 characters of text per message; leave some headroom.
  @board_budget 3800

  @doc """
  The public board under the lock-in lines: the /week layout, but only with
  picks from people who have locked in. A list of messages, normally one; a
  big league spills into more rather than hitting Discord's text limit.
  """
  def board_cards(week, names) do
    locked = Picks.submitted_users(week)
    {picks, records} = picks_of(week, locked)

    status =
      if Picks.closed?(week),
        do: "",
        else:
          "\n-# #{length(locked)} locked in, picks lock <t:#{DateTime.to_unix(Picks.lock_at(week))}:R>"

    picks_cards(week, @card_color, names, picks, records, status)
  end

  defp picks_cards(week, color, names, picks, records, status) do
    leaders =
      if records == [],
        do: "",
        else: "\n" <> Enum.map_join(records, ", ", &"#{player(&1.user_id, names)} #{record(&1)}")

    header = "### #{week_label(week)} picks" <> status <> leaders
    games = Enum.map(Picks.games(week), &game_block(&1, Map.get(picks, &1.id, []), names))

    [header | games]
    |> pack(@board_budget)
    |> Enum.map(fn sections ->
      card(color, sections |> Enum.map(&text/1) |> Enum.intersperse(@divider))
    end)
  end

  # **Eagles @ Jaguars**  <kickoff, or live/final score>
  # (logo) PHI: pillar, Braum
  # (logo) JAX: LEDD, honeybee
  # The winning side's pickers go bold once the game is final.
  defp game_block(g, picks, names) do
    status =
      case g.state do
        "post" -> "final, #{g.away} #{g.away_score}, #{g.home} #{g.home_score}"
        "in" -> "live, #{g.away} #{g.away_score}, #{g.home} #{g.home_score}"
        _ -> "<t:#{DateTime.to_unix(g.kickoff)}:f>"
      end

    sides =
      for abbr <- [g.away, g.home] do
        pickers =
          case for({user_id, ^abbr} <- picks, do: player(user_id, names)) do
            [] -> "nobody"
            names -> Enum.join(names, ", ")
          end

        pickers = if g.winner == abbr, do: "**#{pickers}**", else: pickers
        "#{TeamLogos.markdown(abbr)}#{abbr}: #{pickers}"
      end

    title = "**#{g.away_name || g.away} @ #{g.home_name || g.home}**  #{status}"
    Enum.join([title | sides], "\n")
  end

  # Greedily split sections into messages under the text budget. A section
  # bigger than the budget on its own still gets its own message.
  defp pack(sections, budget) do
    sections
    |> Enum.chunk_while(
      {[], 0},
      fn s, {acc, size} ->
        len = String.length(s)

        if acc != [] and size + len > budget,
          do: {:cont, Enum.reverse(acc), {[s], len}},
          else: {:cont, {[s | acc], size + len}}
      end,
      fn {acc, _} -> {:cont, Enum.reverse(acc), {[], 0}} end
    )
  end

  # Display names lose decorative symbols (stars, sparkles) at either end
  # so lists stay readable; a name that's all symbols is kept as is.
  defp player(user_id, names) do
    case Map.get(names, user_id) do
      nil ->
        "<@#{user_id}>"

      name ->
        case String.replace(name, ~r/^[^\p{L}\p{N}]+|[^\p{L}\p{N}]+$/u, "") do
          "" -> name
          clean -> clean
        end
    end
  end

  def delimit(n) when n < 0, do: "-" <> delimit(-n)

  def delimit(n) do
    n
    |> Integer.to_string()
    |> String.reverse()
    |> String.replace(~r/(\d{3})(?=\d)/, "\\1,")
    |> String.reverse()
  end

  defp card(color, components), do: [%{type: 17, accent_color: color, components: components}]
  defp text(content), do: %{type: 10, content: content}

  defp table(records) do
    records
    |> Enum.with_index(1)
    |> Enum.map_join("\n", fn {r, i} -> "#{i}. #{mention(r)}: #{record(r)}" end)
  end

  defp mention(%{user_id: id}), do: "<@#{id}>"

  defp record(%{w: w, l: l, t: 0}), do: "#{w}-#{l}"
  defp record(%{w: w, l: l, t: t}), do: "#{w}-#{l}-#{t}"

  # Ties count as half a win, like NFL standings.
  defp pct(%{w: w, l: l, t: t}) do
    total = w + l + t
    value = if total == 0, do: 0.0, else: (w + t / 2) / total
    value |> :erlang.float_to_binary(decimals: 3) |> String.replace_leading("0", "")
  end
end

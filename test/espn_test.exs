defmodule Carlos.ESPNTest do
  use ExUnit.Case, async: true

  defp event(id, date, state, away, home) do
    %{
      "id" => id,
      "date" => date,
      "status" => %{"type" => %{"state" => state}},
      "competitions" => [
        %{
          "competitors" => [
            %{
              "homeAway" => "home",
              "team" => %{"abbreviation" => home.abbr, "shortDisplayName" => home[:name]},
              "score" => home.score,
              "winner" => home[:winner]
            },
            %{
              "homeAway" => "away",
              "team" => %{"abbreviation" => away.abbr, "shortDisplayName" => away[:name]},
              "score" => away.score,
              "winner" => away[:winner]
            }
          ]
        }
      ]
    }
  end

  test "parses games, kickoff times without seconds, and winners" do
    body = %{
      "season" => %{"year" => 2026, "type" => 2},
      "week" => %{"number" => 5},
      "events" => [
        event(
          "1",
          "2026-10-09T00:15Z",
          "post",
          %{abbr: "TB", name: "Buccaneers", score: "24", winner: true},
          %{
            abbr: "DAL",
            name: "Cowboys",
            score: "10",
            winner: false
          }
        ),
        event("2", "2026-10-11T17:00Z", "pre", %{abbr: "PHI", score: "0"}, %{
          abbr: "JAX",
          score: "0"
        }),
        event("3", "2026-10-11T20:25Z", "post", %{abbr: "SF", score: "20", winner: false}, %{
          abbr: "LAR",
          score: "20",
          winner: false
        })
      ]
    }

    [final, upcoming, tie] = Carlos.ESPN.parse(body)

    assert %{id: "1", season: 2026, season_type: 2, week: 5, away: "TB", home: "DAL"} = final
    assert {final.away_name, final.home_name} == {"Buccaneers", "Cowboys"}
    assert final.kickoff == ~U[2026-10-09 00:15:00Z]
    assert {final.away_score, final.home_score, final.winner} == {24, 10, "TB"}
    assert upcoming.winner == nil
    assert tie.winner == "TIE"
  end

  test "ignores odds" do
    odds = fn away_close, home_close, away_open, home_open ->
      [
        %{
          "moneyline" => %{
            "away" => %{"close" => %{"odds" => away_close}, "open" => %{"odds" => away_open}},
            "home" => %{"close" => %{"odds" => home_close}, "open" => %{"odds" => home_open}}
          }
        }
      ]
    end

    with_odds = fn event, odds ->
      update_in(event, ["competitions"], fn [comp] -> [Map.put(comp, "odds", odds)] end)
    end

    body = %{
      "season" => %{"year" => 2026, "type" => 2},
      "week" => %{"number" => 6},
      "events" => [
        event("1", "2026-10-16T00:15Z", "pre", %{abbr: "SEA", score: "0"}, %{
          abbr: "DEN",
          score: "0"
        })
        |> with_odds.(odds.("-142", "+120", "-130", "+110")),
        event("2", "2026-10-18T17:00Z", "pre", %{abbr: "NYG", score: "0"}, %{
          abbr: "NYJ",
          score: "0"
        })
        |> with_odds.(odds.("EVEN", "-110", nil, "junk")),
        event("3", "2026-10-18T17:00Z", "in", %{abbr: "KC", score: "7"}, %{
          abbr: "LV",
          score: "0"
        })
      ]
    }

    for game <- Carlos.ESPN.parse(body) do
      for key <- [:away_ml, :home_ml, :away_ml_open, :home_ml_open],
          do: refute(Map.has_key?(game, key))
    end
  end

  defp body(events),
    do: %{
      "season" => %{"year" => 2026, "type" => 2},
      "week" => %{"number" => 5},
      "events" => events
    }

  test "cancelled and postponed games get no winner" do
    cancelled =
      event("4", "2026-10-11T17:00Z", "post", %{abbr: "BUF", score: "0"}, %{
        abbr: "CIN",
        score: "0"
      })
      |> put_in(["status", "type", "completed"], false)

    assert [%{state: "post", winner: nil}] = Carlos.ESPN.parse(body([cancelled]))

    tie = put_in(cancelled, ["status", "type", "completed"], true)
    assert [%{winner: "TIE"}] = Carlos.ESPN.parse(body([tie]))
  end

  test "a malformed event is skipped, the rest parse" do
    good =
      event("5", "2026-10-11T17:00Z", "pre", %{abbr: "PHI", score: "0"}, %{
        abbr: "JAX",
        score: "0"
      })

    bad_date = %{
      event("6", "garbage", "pre", %{abbr: "SF", score: "0"}, %{abbr: "LAR", score: "0"})
      | "date" => "garbage"
    }

    bad = %{"id" => "bad", "competitions" => []}

    log =
      ExUnit.CaptureLog.capture_log(fn ->
        assert [%{id: "5"}] = Carlos.ESPN.parse(body([bad, good, bad_date]))
      end)

    assert log =~ "bad"
    assert log =~ "6"
  end
end

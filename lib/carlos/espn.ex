defmodule Carlos.ESPN do
  @moduledoc "Fetches NFL games from ESPN's public (unofficial) scoreboard API."
  require Logger

  @url "https://site.api.espn.com/apis/site/v2/sports/football/nfl/scoreboard"

  @doc """
  Fetches games. With no week, ESPN returns whatever it considers the current week.
  Returns `{:ok, [game_attrs]}` ready to upsert into `games`.
  """
  def fetch(week \\ nil) do
    params =
      case week do
        nil -> []
        {season, type, num} -> [dates: season, seasontype: type, week: num]
      end

    case Req.get(@url, params: params, retry: :transient) do
      {:ok, %{status: 200, body: body}} -> {:ok, parse(body)}
      {:ok, %{status: status}} -> {:error, {:http, status}}
      {:error, reason} -> {:error, reason}
    end
  end

  @doc "Game attrs for each event. A malformed event is logged and skipped."
  def parse(
        %{"season" => %{"year" => season, "type" => type}, "week" => %{"number" => week}} = body
      ) do
    for event <- body["events"] || [],
        game = parse_event(event, season, type, week),
        do: game
  end

  defp parse_event(event, season, type, week) do
    [comp | _] = event["competitions"]
    teams = Map.new(comp["competitors"], &{&1["homeAway"], &1})
    status = event["status"]["type"]

    %{
      id: event["id"],
      season: season,
      season_type: type,
      week: week,
      kickoff: parse_time(event["date"]),
      away: teams["away"]["team"]["abbreviation"],
      home: teams["home"]["team"]["abbreviation"],
      away_name: teams["away"]["team"]["shortDisplayName"],
      home_name: teams["home"]["team"]["shortDisplayName"],
      away_score: score(teams["away"]),
      home_score: score(teams["home"]),
      state: status["state"],
      winner: winner(status["state"], status["completed"], teams)
    }
  rescue
    e ->
      Logger.warning("ESPN: skipped event #{inspect(event["id"])}: #{Exception.message(e)}")
      nil
  end

  # Cancelled and postponed games are "post" but not completed: nobody wins.
  # A missing `completed` counts as completed.
  defp winner("post", completed, teams) when completed != false do
    cond do
      teams["home"]["winner"] -> teams["home"]["team"]["abbreviation"]
      teams["away"]["winner"] -> teams["away"]["team"]["abbreviation"]
      true -> "TIE"
    end
  end

  defp winner(_state, _completed, _teams), do: nil

  defp score(%{"score" => s}) when is_binary(s), do: String.to_integer(s)
  defp score(_), do: nil

  # ESPN sends "2026-10-09T00:15Z" (no seconds), which DateTime won't parse as-is.
  defp parse_time(str) do
    case str |> String.replace(~r/T(\d\d:\d\d)Z$/, "T\\1:00Z") |> DateTime.from_iso8601() do
      {:ok, dt, 0} -> dt
      other -> raise ArgumentError, "bad kickoff #{inspect(str)}: #{inspect(other)}"
    end
  end
end

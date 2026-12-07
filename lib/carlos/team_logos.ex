defmodule Carlos.TeamLogos do
  @moduledoc """
  Team logos as the bot's own application emojis, shown next to team names
  in the picks dropdowns and on the board. On startup, any missing logos are
  uploaded from ESPN, so a fresh bot sets itself up.
  """
  require Logger

  alias Carlos.AppEmojis

  @teams ~w(ARI ATL BAL BUF CAR CHI CIN CLE DAL DEN DET GB HOU IND JAX KC
            LAC LAR LV MIA MIN NE NO NYG NYJ PHI PIT SEA SF TB TEN WSH)

  @doc "Upload any missing logos and cache abbreviation => emoji id."
  def sync do
    existing =
      for %{"name" => "nfl_" <> abbr, "id" => id} <- AppEmojis.list(), into: %{} do
        {String.upcase(abbr), id}
      end

    uploaded =
      for abbr <- @teams,
          not Map.has_key?(existing, abbr),
          id = AppEmojis.create(name(abbr), logo_url(abbr)),
          id != nil,
          into: %{} do
        {abbr, id}
      end

    ids = Map.merge(existing, uploaded)
    :persistent_term.put(__MODULE__, ids)

    Logger.info(
      "Team logos ready (#{map_size(ids)}/#{length(@teams)}, #{map_size(uploaded)} new)"
    )
  end

  @doc "Emoji for a select option, or nil if that logo isn't available."
  def emoji(abbr) do
    case :persistent_term.get(__MODULE__, %{}) do
      %{^abbr => id} -> %{id: id, name: name(abbr)}
      _ -> nil
    end
  end

  @doc "Inline logo for message text (with a trailing space), or \"\" if unavailable."
  def markdown(abbr) do
    case emoji(abbr) do
      %{id: id, name: name} -> "<:#{name}:#{id}> "
      nil -> ""
    end
  end

  defp name(abbr), do: "nfl_" <> String.downcase(abbr)

  defp logo_url(abbr) do
    "https://a.espncdn.com/combiner/i?img=/i/teamlogos/nfl/500/#{String.downcase(abbr)}.png&h=128&w=128"
  end
end

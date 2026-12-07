defmodule Carlos.BotTest do
  use ExUnit.Case, async: true

  test "stale commands are the removed ones only" do
    existing = [
      %{id: 1, name: "shop"},
      %{id: 2, name: "picks"},
      %{id: 3, name: "top"},
      %{id: 4, name: "yap"},
      %{id: 5, name: "market"},
      %{id: 6, name: "wallet"}
    ]

    assert Carlos.Bot.stale_command_ids(existing) == [1, 3, 5, 6]
  end
end

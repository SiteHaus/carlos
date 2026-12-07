defmodule Carlos.CooldownTest do
  use ExUnit.Case, async: true

  alias Carlos.Cooldown

  test "once per window per key" do
    t = ~U[2026-10-18 20:00:00Z]
    key = {:top, System.unique_integer()}
    assert Cooldown.check(key, 600, t) == :ok
    assert {:wait, ~U[2026-10-18 20:10:00Z]} = Cooldown.check(key, 600, DateTime.add(t, 60))
    assert Cooldown.check(key, 600, DateTime.add(t, 600)) == :ok
  end

  test "keys don't share a window" do
    t = ~U[2026-10-18 20:00:00Z]
    assert Cooldown.check({:top, System.unique_integer()}, 600, t) == :ok
    assert Cooldown.check({:top, System.unique_integer()}, 600, t) == :ok
  end
end

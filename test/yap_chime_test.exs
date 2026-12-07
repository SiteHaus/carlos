defmodule Carlos.Yap.ChimeTest do
  use ExUnit.Case, async: false

  alias Carlos.Yap.Chime

  @t ~U[2026-10-29 20:00:00Z]

  setup do
    old = Application.get_env(:carlos, :yap_chime_channels)
    ch = System.unique_integer([:positive])
    Application.put_env(:carlos, :yap_chime_channels, [ch])
    on_exit(fn -> Application.put_env(:carlos, :yap_chime_channels, old) end)
    {:ok, ch: ch}
  end

  test "only in chime channels, only on a winning roll", %{ch: ch} do
    refute Chime.roll?(ch + 1, @t, fn -> 0.0 end)
    refute Chime.roll?(ch, @t, fn -> 0.5 end)
    assert Chime.roll?(ch, @t, fn -> 0.0 end)
  end

  test "at most once per gap, losing rolls don't use it up", %{ch: ch} do
    refute Chime.roll?(ch, @t, fn -> 0.9 end)
    assert Chime.roll?(ch, @t, fn -> 0.0 end)
    refute Chime.roll?(ch, DateTime.add(@t, 60), fn -> 0.0 end)
    assert Chime.roll?(ch, DateTime.add(@t, 300), fn -> 0.0 end)
  end

  test "answers to the same person are at most one per second" do
    user = System.unique_integer([:positive])
    assert Chime.answer_allowed?(user, @t)
    refute Chime.answer_allowed?(user, DateTime.add(@t, 0))
    assert Chime.answer_allowed?(user, DateTime.add(@t, 1))
    assert Chime.answer_allowed?(user + 1, DateTime.add(@t, 1))
  end

  test "the chance is 1 in 15", %{ch: ch} do
    assert Chime.roll?(ch, @t, fn -> 1 / 15 - 0.001 end)
    refute Chime.roll?(ch, DateTime.add(@t, 600), fn -> 1 / 15 end)
  end
end

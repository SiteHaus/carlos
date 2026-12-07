defmodule Carlos.Yap.SheldonTest do
  use ExUnit.Case, async: false

  alias Carlos.Yap.Sheldon

  @t ~U[2026-12-05 20:00:00Z]

  setup do
    old = Application.get_env(:carlos, :sheldon_user_id)
    Application.put_env(:carlos, :sheldon_user_id, 4242)
    Agent.update(Sheldon, fn _ -> %{count: 0, last: nil} end)
    on_exit(fn -> Application.put_env(:carlos, :sheldon_user_id, old) end)
  end

  test "round cap and reset" do
    state = %{count: 0, last: nil}

    state =
      Enum.reduce([0, 10, 20, 30], state, fn s, acc ->
        assert {:answer, acc} = Sheldon.next_round(acc, DateTime.add(@t, s), 4, 600)
        acc
      end)

    assert {:quiet, quiet} = Sheldon.next_round(state, DateTime.add(@t, 40), 4, 600)
    assert {:quiet, _} = Sheldon.next_round(quiet, DateTime.add(@t, 40 + 599), 4, 600)
    assert {:answer, %{count: 1}} = Sheldon.next_round(quiet, DateTime.add(@t, 40 + 600), 4, 600)
  end

  test "answer? uses config" do
    for _ <- 1..4, do: assert(Sheldon.answer?(@t))
    refute Sheldon.answer?(@t)
  end
end

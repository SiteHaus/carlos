defmodule Carlos.Yap.ChainTest do
  use ExUnit.Case, async: true

  alias Carlos.Yap.Chain

  defp always_first(_n), do: 1

  test "a single message with no repeated words walks back exactly" do
    c = Chain.new(2) |> Chain.add(~w(go titans now))
    assert Chain.walk(c, nil, &always_first/1) == {:ok, ~w(go titans now)}
  end

  test "back-off branches where two messages share a word" do
    c =
      Chain.new(2)
      |> Chain.add(~w(the titans are gonna lose))
      |> Chain.add(~w(i am gonna get tacos))

    # After "are gonna" (one follower: lose), back-off to "gonna" (lose, get) lets it switch.
    :rand.seed(:exsss, 42)
    outputs = for _ <- 1..100, do: elem(Chain.walk(c, nil), 1)
    assert ~w(the titans are gonna get tacos) in outputs
  end

  test "remove is the inverse of add" do
    base = Chain.new(2) |> Chain.add(~w(a b c))
    assert base |> Chain.add(~w(a x c)) |> Chain.remove(~w(a x c)) == base
    assert Chain.new(2) |> Chain.add(~w(a b)) |> Chain.remove(~w(a b)) == Chain.new(2)
  end

  test "seeded walk starts at the seed, case-insensitive" do
    c = Chain.new(2) |> Chain.add(~w(TITANS!! are bad)) |> Chain.add(~w(go titans go))
    assert {:ok, [first | rest]} = Chain.walk(c, "Titans", &always_first/1)
    assert first in ["TITANS!!", "titans"]
    assert rest != []
    assert Chain.walk(c, "jets", &always_first/1) == {:error, :unknown_seed}
    assert Chain.walk(Chain.new(2), nil, &always_first/1) == {:error, :empty}
  end

  # The seed is shown the way someone actually typed it, never the raw input.
  test "seeded walks start with the stored spelling" do
    c = Chain.new(2) |> Chain.add(~w(TITANS!! are bad))
    assert {:ok, ["TITANS!!" | _]} = Chain.walk(c, "Titans?!?!", &always_first/1)
    c = Chain.remove(c, ~w(TITANS!! are bad)) |> Chain.add(~w(go titans go))
    assert {:ok, ["titans" | _]} = Chain.walk(c, "TITANS", &always_first/1)
  end

  test "walks stop at 30 words" do
    c = Chain.new(1) |> Chain.add(~w(la la))
    {:ok, words} = Chain.walk(c, nil, fn n -> n end)
    assert length(words) == 30
  end

  test "frequency counts every spelling of a word" do
    c = Chain.new(2) |> Chain.add(~w(TITANS!! are bad)) |> Chain.add(~w(go titans go))
    assert Chain.frequency(c, "titans") == 2
    assert Chain.frequency(c, "go") == 2
    assert Chain.frequency(c, "bad") == 1
    assert Chain.frequency(c, "jets") == 0
  end

  test "knows? uses normalized words" do
    c = Chain.new(2) |> Chain.add(~w(TITANS!!))
    assert Chain.knows?(c, "titans")
    refute Chain.knows?(c, "jets")
  end

  test "order 3 still produces valid walks" do
    c = Chain.new(3) |> Chain.add(~w(one two three four)) |> Chain.add(~w(two three five))

    for seed <- 1..20 do
      assert {:ok, [_ | _]} = Chain.walk(c, nil, fn n -> rem(seed, n) + 1 end)
    end
  end

  test "walk_with_choices counts steps where different words could follow" do
    c = Chain.new(2) |> Chain.add(~w(go titans now)) |> Chain.add(~w(go jets now))
    assert {:ok, ~w(go jets now), 1} = Chain.walk_with_choices(c, nil, &always_first/1, 0)

    # Stopping vs going on is not a choice of words.
    c = Chain.new(2) |> Chain.add(~w(go titans)) |> Chain.add(~w(titans now))
    assert {:ok, ~w(go titans), 0} = Chain.walk_with_choices(c, "go", &always_first/1, 0)

    assert {:ok, _, 0} =
             Chain.walk_with_choices(
               Chain.new(2) |> Chain.add(~w(go titans now)),
               nil,
               &always_first/1,
               0
             )
  end
end

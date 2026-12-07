defmodule Carlos.Yap.ModelTest do
  use ExUnit.Case, async: true

  alias Carlos.Yap.{Model, Parrot}

  @titans "the titans are gonna lose again tonight"
  @tacos "honestly i am gonna get tacos after work"

  test "a lone message is never repeated" do
    m = Model.new(2) |> Model.add(1, @titans)
    assert Model.yap(m) == {:error, :parrot}
  end

  test "a remix gets through" do
    m = Model.new(2) |> Model.add(1, @titans) |> Model.add(2, @tacos)
    results = for _ <- 1..100, do: Model.yap(m)
    assert {:ok, text} = Enum.find(results, &match?({:ok, _}, &1))
    refute text in [@titans, @tacos]
  end

  test "parrot? catches near-copies, allows short shared runs" do
    p = Parrot.new() |> Parrot.add(1, String.split(@titans))
    assert Parrot.parrot?(p, ~w(the titans are gonna lose again), 2)
    assert Parrot.parrot?(p, ~w(The Titans are gonna lose again tonight!), 2)
    refute Parrot.parrot?(p, ~w(the titans are gonna get tacos after work), 2)
    p = Parrot.remove(p, 1)
    refute Parrot.parrot?(p, ~w(the titans are gonna lose again), 2)
  end

  # Like real group chat: most messages are a word or two.
  test "a chat full of one-word messages still yaps reliably" do
    m =
      Enum.reduce(1..40, Model.new(2), fn i, acc ->
        Model.add(acc, i, Enum.random(~w(lol fr what lmao bruh)))
      end)
      |> Model.add(100, "lol that is so funny man")
      |> Model.add(101, "what is wrong with you dude")
      |> Model.add(102, "bruh that game was wild")
      |> Model.add(103, "the game was so bad")
      |> Model.add(104, "you are so wrong about that")
      |> Model.add(105, "what game are you watching")
      |> Model.add(106, "that dude is wild lol")
      |> Model.add(107, "lmao you are funny")

    :rand.seed(:exsss, 7)
    results = for _ <- 1..100, do: Model.yap(m)
    assert Enum.count(results, &match?({:ok, _}, &1)) >= 98
  end

  test "short outputs count as failures" do
    m = Model.new(2) |> Model.add(1, "lol") |> Model.add(2, "lmao")
    assert Model.yap(m) == {:error, :parrot}
  end

  test "empty and unknown seed" do
    assert Model.yap(Model.new(2)) == {:error, :empty}
    m = Model.new(2) |> Model.add(1, "go titans go") |> Model.add(2, "titans are bad")
    assert Model.yap(m, "jets") == {:error, :unknown_seed}
  end

  test "remove undoes add" do
    base = Model.new(2) |> Model.add(1, "a b c d")
    assert base |> Model.add(2, "x y z") |> Model.remove(2, "x y z") == base
  end

  test "removing an id that was never added changes nothing" do
    base = Model.new(2) |> Model.add(1, "a b c d")
    assert Model.remove(base, 99, "never added") == base
    assert Model.remove(base, 99, "a b c d") == base
  end

  test "a sentence stitched from overlapping pieces is never posted" do
    m =
      Model.new(2)
      |> Model.add(1, "zork blarg quib")
      |> Model.add(2, "blarg quib floon wex")
      |> Model.add(3, "floon wex yorp")

    results = for _ <- 1..200, do: Model.yap(m, "zork")
    refute {:ok, "zork blarg quib floon wex yorp"} in results
    refute Enum.any?(results, &match?({:ok, _}, &1))
  end
end

defmodule Carlos.Yap.Chain do
  @moduledoc """
  A word-level Markov chain. For every k from 1 to `order` it maps the
  previous k words to the words that followed them, with counts, so a
  message can be removed again by decrementing.

  Keys are normalized words (`Clean.normalize_word/1`), so "TITANS!!" and
  "titans" share a key; followers keep the word as it was typed. Messages are
  wrapped in `:start` and `:end`. `forms` counts how each key was spelled, so
  a seeded walk opens with a real spelling instead of whatever was asked for.
  """
  alias Carlos.Yap.Clean

  defstruct order: 2, next: %{}, forms: %{}

  @max_words 30

  def new(order) when order in 1..3, do: %__MODULE__{order: order}

  def add(chain, words), do: update(chain, words, 1)
  def remove(chain, words), do: update(chain, words, -1)

  def knows?(chain, word), do: Map.has_key?(chain.next, [Clean.normalize_word(word)])

  @doc "How many times the word was said, in any spelling."
  def frequency(chain, word) do
    chain.forms |> Map.get(Clean.normalize_word(word), %{}) |> Map.values() |> Enum.sum()
  end

  @doc """
  Random-walk a message. With a seed, the walk starts at that word, in its
  most common stored spelling. `rand` works like `:rand.uniform/1`.

  At each step it backs off: the longest context whose followers branch
  (more than one distinct word) wins, so walks drift between messages
  instead of replaying one. If nothing branches, the longest context does.

  Before `min_words` it won't stop if anything else could follow: most chat
  messages are a word or two, so walks would otherwise mostly end at "lol".
  """
  def walk(chain, seed, rand \\ &:rand.uniform/1, min_words \\ 0) do
    with {:ok, words, _choices} <- walk_with_choices(chain, seed, rand, min_words),
         do: {:ok, words}
  end

  @doc """
  `walk/4`, also counting the steps where two or more different words could
  have come next. Stopping vs going on doesn't count. A walk with no choices
  only replays chat word for word (maybe stitched across messages that
  overlap), so it's a copy even when no single message matches it.
  """
  def walk_with_choices(%{next: next}, _seed, _rand, _min) when map_size(next) == 0,
    do: {:error, :empty}

  def walk_with_choices(chain, nil, rand, min),
    do: ok(walk(chain, [:start], [], 0, rand, min))

  def walk_with_choices(chain, seed, rand, min) do
    if knows?(chain, seed),
      do: ok(walk(chain, [Clean.normalize_word(seed)], [spelling(chain, seed)], 0, rand, min)),
      else: {:error, :unknown_seed}
  end

  defp ok({words, choices}), do: {:ok, words, choices}

  defp walk(_chain, _history, out, choices, _rand, _min) when length(out) >= @max_words,
    do: {Enum.reverse(out), choices}

  defp walk(chain, history, out, choices, rand, min) do
    followers = followers(chain, history)

    followers =
      if length(out) < min and map_size(followers) > 1,
        do: Map.delete(followers, :end),
        else: followers

    choices = if map_size(Map.delete(followers, :end)) > 1, do: choices + 1, else: choices

    case pick(followers, rand) do
      :end ->
        {Enum.reverse(out), choices}

      word ->
        walk(chain, history ++ [Clean.normalize_word(word)], [word | out], choices, rand, min)
    end
  end

  defp spelling(chain, seed) do
    chain.forms
    |> Map.fetch!(Clean.normalize_word(seed))
    |> Enum.max_by(fn {form, count} -> {count, form} end)
    |> elem(0)
  end

  defp followers(chain, history) do
    contexts =
      for k <- min(chain.order, length(history))..1//-1,
          followers = chain.next[Enum.take(history, -k)],
          do: followers

    Enum.find(contexts, &(map_size(&1) > 1)) || List.first(contexts) || %{end: 1}
  end

  defp pick(followers, rand) do
    sorted = Enum.sort(followers)
    target = rand.(Enum.sum(Map.values(followers)))

    Enum.reduce_while(sorted, target, fn {word, count}, left ->
      if left <= count, do: {:halt, word}, else: {:cont, left - count}
    end)
  end

  defp update(chain, words, delta) do
    tokens = [:start | words] ++ [:end]
    keys = Enum.map(tokens, &normalize/1)

    pairs =
      for j <- 1..(length(tokens) - 1),
          k <- 1..chain.order,
          j - k >= 0,
          do: {Enum.slice(keys, (j - k)..(j - 1)), Enum.at(tokens, j)}

    forms =
      for(w <- words, do: {Clean.normalize_word(w), w})
      |> Enum.reduce(chain.forms, &bump(&1, &2, delta))

    %{chain | next: Enum.reduce(pairs, chain.next, &bump(&1, &2, delta)), forms: forms}
  end

  defp bump({key, word}, next, delta) do
    followers = Map.get(next, key, %{})
    count = Map.get(followers, word, 0) + delta

    followers =
      if count > 0, do: Map.put(followers, word, count), else: Map.delete(followers, word)

    if followers == %{}, do: Map.delete(next, key), else: Map.put(next, key, followers)
  end

  defp normalize(token) when is_atom(token), do: token
  defp normalize(word), do: Clean.normalize_word(word)
end

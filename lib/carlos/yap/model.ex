defmodule Carlos.Yap.Model do
  @moduledoc """
  One yap model: a chain plus the parrot check over the same messages.
  `yap/3` retries walks until one is long enough and not a copy: not near
  a stored message, and not a walk that never had a choice of words (which
  just replays chat, possibly stitched from overlapping messages).
  """
  alias Carlos.Yap.{Chain, Parrot}

  defstruct [:chain, :parrot, :order]

  # Walks are cheap (microseconds), and short-message chats need many tries.
  @attempts 50
  @min_words 3

  def new(order), do: %__MODULE__{chain: Chain.new(order), parrot: Parrot.new(), order: order}

  @doc "Learn a stored message (its cleaned text). Adding an id twice is a no-op."
  def add(model, id, content) do
    if Parrot.has?(model.parrot, id) do
      model
    else
      words = String.split(content)
      %{model | chain: Chain.add(model.chain, words), parrot: Parrot.add(model.parrot, id, words)}
    end
  end

  @doc "Unlearn a message. An id this model never learned is a no-op."
  def remove(model, id, content) do
    if Parrot.has?(model.parrot, id) do
      words = String.split(content)
      %{model | chain: Chain.remove(model.chain, words), parrot: Parrot.remove(model.parrot, id)}
    else
      model
    end
  end

  def knows?(model, word), do: Chain.knows?(model.chain, word)

  def frequency(model, word), do: Chain.frequency(model.chain, word)

  def empty?(model), do: model.parrot.messages == %{}

  def yap(model, seed \\ nil, rand \\ &:rand.uniform/1) do
    attempt(model, seed, rand, @attempts)
  end

  defp attempt(_model, _seed, _rand, 0), do: {:error, :parrot}

  defp attempt(model, seed, rand, left) do
    with {:ok, words, choices} <- Chain.walk_with_choices(model.chain, seed, rand, @min_words) do
      if length(words) >= @min_words and choices > 0 and
           not Parrot.parrot?(model.parrot, words, model.order),
         do: {:ok, Enum.join(words, " ")},
         else: attempt(model, seed, rand, left - 1)
    end
  end
end

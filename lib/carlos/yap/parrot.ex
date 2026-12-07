defmodule Carlos.Yap.Parrot do
  @moduledoc """
  Catches output that's a real message, or nearly. A candidate is a parrot
  if it equals a stored message, or if a run of
  `max(order + 2, floor(0.7 * length) + 1)` of its words appears, in order,
  in one stored message. Words compare normalized.

  Every 3-word run is indexed to the messages containing it, so a check
  only looks at messages that share the run's first three words.
  """
  alias Carlos.Yap.Clean

  defstruct messages: %{}, exact: %{}, grams: %{}

  @gram 3

  def new, do: %__MODULE__{}

  def has?(parrot, id), do: Map.has_key?(parrot.messages, id)

  def add(parrot, id, words) do
    if has?(parrot, id) do
      parrot
    else
      norm = normalize(words)

      %{
        parrot
        | messages: Map.put(parrot.messages, id, norm),
          exact: Map.update(parrot.exact, norm, 1, &(&1 + 1)),
          grams:
            Enum.reduce(grams(norm), parrot.grams, fn g, acc ->
              Map.update(acc, g, MapSet.new([id]), &MapSet.put(&1, id))
            end)
      }
    end
  end

  def remove(parrot, id) do
    case Map.pop(parrot.messages, id) do
      {nil, _} ->
        parrot

      {norm, messages} ->
        exact =
          case parrot.exact[norm] do
            1 -> Map.delete(parrot.exact, norm)
            n -> Map.put(parrot.exact, norm, n - 1)
          end

        grams =
          Enum.reduce(grams(norm), parrot.grams, fn g, acc ->
            ids = MapSet.delete(acc[g], id)
            if MapSet.size(ids) == 0, do: Map.delete(acc, g), else: Map.put(acc, g, ids)
          end)

        %{parrot | messages: messages, exact: exact, grams: grams}
    end
  end

  def parrot?(parrot, words, order) do
    norm = normalize(words)
    run = max(order + 2, floor(0.7 * length(norm)) + 1)

    Map.has_key?(parrot.exact, norm) or
      (length(norm) >= run and
         norm
         |> Enum.chunk_every(run, 1, :discard)
         |> Enum.any?(&copied?(parrot, &1)))
  end

  defp copied?(parrot, window) do
    parrot.grams
    |> Map.get(Enum.take(window, @gram), MapSet.new())
    |> Enum.any?(&contains?(parrot.messages[&1], window))
  end

  defp contains?(list, sub) when length(list) < length(sub), do: false

  defp contains?([_ | rest] = list, sub),
    do: List.starts_with?(list, sub) or contains?(rest, sub)

  defp grams(norm), do: norm |> Enum.chunk_every(@gram, 1, :discard) |> Enum.uniq()

  defp normalize(words), do: Enum.map(words, &Clean.normalize_word/1)
end

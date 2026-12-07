defmodule Carlos.Yap.Clean do
  @moduledoc """
  Text cleanup for Yap: what Carlos keeps from a message, how words compare,
  and spotting the opt-in phrase.
  """

  @phrase "hello carlos i give you permission to look at my message history"

  def phrase, do: @phrase

  @doc """
  Drops links (bare domains too), user/role/channel mentions and @everyone/@here (so remixes can
  never ping), keeps custom emoji, and collapses whitespace. May return "".
  """
  def clean(content) do
    content
    |> String.replace(~r{https?://\S+}, " ")
    |> String.replace(~r{\bwww\.\S+}i, " ")
    # A domain with a path; the label before the "/" needs a letter, so
    # ratings like "8.5/10" stay.
    |> String.replace(~r{\b[\w-]+(\.[\w-]+)*\.[\w-]*[a-z][\w-]*/\S*}i, " ")
    |> String.replace(
      ~r{\b[\w-]+\.(com|net|org|gg|io|tv|co|me|ly|be|app|dev|xyz|us|uk|ca)\b\S*}i,
      " "
    )
    |> String.replace(~r/<(@[!&]?|#)\d+>/, " ")
    |> String.replace(~r/@(everyone|here)\b/, " ")
    |> String.split()
    |> Enum.join(" ")
  end

  @doc "The whole message is the opt-in phrase, ignoring case and punctuation."
  def opt_in?(content) do
    content
    |> String.downcase()
    |> String.replace(~r/[^\p{L}\p{N}\s]/u, "")
    |> String.split()
    |> Enum.join(" ") == @phrase
  end

  @doc "Worth learning: something left after cleaning, not a command, not the phrase."
  def learnable?(content) do
    cleaned = clean(content)

    cleaned != "" and not String.starts_with?(cleaned, ["/", "!"]) and not opt_in?(content)
  end

  @doc """
  How words compare in the chain: lowercase, outer punctuation trimmed
  ("TITANS!!" is "titans"). A word that's all punctuation stays as is.
  """
  def normalize_word(word) do
    case word
         |> String.downcase()
         |> String.replace(~r/^[^\p{L}\p{N}<]+|[^\p{L}\p{N}>]+$/u, "") do
      "" -> String.downcase(word)
      trimmed -> trimmed
    end
  end
end

defmodule Carlos.Yap.Copy do
  @moduledoc """
  Every fixed line Yap says. Remixes are where Carlos is unhinged; these are
  plain and formal; agree new lines with the maintainers before adding them.
  """
  alias Carlos.Text
  alias Carlos.Yap.Clean

  def permission_received, do: "Permission received. Reading your message history now."
  def backfill_done(n), do: "Done. Learned from #{Text.delimit(n)} of your messages."
  def backfill_empty, do: "Done. No past messages found, so I'll learn from new ones."
  def not_enough, do: "Not enough messages to work with yet."
  def no_permission(user_id), do: "<@#{user_id}> hasn't given permission."
  def nobody_opted_in, do: "Nobody has given permission yet. To opt in, send: #{Clean.phrase()}"
  def unknown_word(word), do: ~s(No messages mention "#{word}" yet.)
  def cooldown, do: "Try again in a few seconds."
  def forgot, do: "Done. Your messages have been deleted and I've stopped reading them."
  def nothing_to_forget, do: "I don't have any of your messages."

  def yap_description, do: "Generate a message from the group's chat"
  def person_description, do: "Use only this person's messages"
  def about_description, do: "Start with this word"
  def forget_description, do: "Delete your stored messages and stop collecting them"
end

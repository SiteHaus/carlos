defmodule Carlos.Yap.ListenerTest do
  use ExUnit.Case, async: false

  alias Carlos.Yap.{Copy, Listener}

  setup do
    old = Application.get_env(:carlos, :guild_id)
    Application.put_env(:carlos, :guild_id, 1)
    on_exit(fn -> Application.put_env(:carlos, :guild_id, old) end)
  end

  defp msg(content, opts \\ []) do
    %{
      id: 500,
      channel_id: 10,
      guild_id: Keyword.get(opts, :guild_id, 1),
      author: %{id: 7, bot: Keyword.get(opts, :bot, false)},
      content: content
    }
  end

  test "opt-in phrase from anyone human" do
    phrase = "Hello Carlos, I give you permission to look at my message history"
    assert Listener.action(msg(phrase), false, true) == :opt_in
    assert Listener.action(msg(phrase), true, true) == :opt_in
    assert Listener.action(msg(phrase, bot: true), false, true) == :ignore
  end

  test "learns only from opted-in humans in our guild" do
    assert Listener.action(msg("go titans https://x.com"), true, true) == {:learn, "go titans"}
    assert Listener.action(msg("go titans"), false, true) == :ignore
    assert Listener.action(msg("go titans", bot: true), true, true) == :ignore
    assert Listener.action(msg("go titans", guild_id: 42), true, true) == :ignore
    assert Listener.action(msg("go titans", guild_id: nil), true, true) == :ignore
    assert Listener.action(msg("/yap"), true, true) == :ignore
    assert Listener.action(msg("https://x.com"), true, true) == :ignore
  end

  test "nothing is learned in a channel that isn't public; opting in still works" do
    assert Listener.action(msg("go titans"), true, false) == :ignore
    assert Listener.action(msg(Carlos.Yap.Clean.phrase()), false, false) == :opt_in
  end

  # Discord leaves `bot` out for humans, so real structs have bot: nil.
  test "humans with bot: nil are handled" do
    human = %{msg("go titans") | author: %Nostrum.Struct.User{id: 7}}
    assert Listener.action(human, true, true) == {:learn, "go titans"}
  end

  test "replies survive Nostrum's allowed_mentions handling and never ping" do
    options = Listener.reply_options(500, "hi")
    prepared = Nostrum.Api.Helpers.prepare_allowed_mentions(options)
    assert prepared.allowed_mentions == %{parse: []}
    assert prepared.message_reference == %{message_id: 500, fail_if_not_exists: false}
  end

  @carlos 999

  test "@-mentioning Carlos or replying to him addresses him" do
    base = Map.merge(msg("what about the titans"), %{mentions: [], referenced_message: nil})
    refute Listener.addressed?(base, @carlos)
    assert Listener.addressed?(%{base | mentions: [%{id: @carlos}]}, @carlos)
    refute Listener.addressed?(%{base | mentions: [%{id: 5}]}, @carlos)
    assert Listener.addressed?(%{base | referenced_message: %{author: %{id: @carlos}}}, @carlos)
    refute Listener.addressed?(%{base | referenced_message: %{author: %{id: 5}}}, @carlos)
    refute Listener.addressed?(%{base | mentions: [%{id: @carlos}]}, nil)
    # Plain maps without the fields (and nil mentions) are fine too.
    refute Listener.addressed?(msg("hi"), @carlos)
  end

  describe "Sheldon" do
    setup do
      old = Application.get_env(:carlos, :sheldon_user_id)
      Application.put_env(:carlos, :sheldon_user_id, 4242)
      on_exit(fn -> Application.put_env(:carlos, :sheldon_user_id, old) end)
      :ok
    end

    defp sheldon(content, opts \\ []) do
      m = msg(content, Keyword.put(opts, :bot, true))
      %{m | author: %{id: 4242, bot: true}}
    end

    test "sheldon is recognized only in our guild" do
      assert Listener.from_sheldon?(sheldon("hey carlos"))
      refute Listener.from_sheldon?(sheldon("hey carlos", guild_id: 42))
      refute Listener.from_sheldon?(msg("hey carlos", bot: true))
      refute Listener.from_sheldon?(msg("hey carlos"))
      # Never learned from, even if opted in somehow.
      assert Listener.action(sheldon("hey carlos"), true, true) == :ignore

      Application.put_env(:carlos, :sheldon_user_id, nil)
      refute Listener.from_sheldon?(sheldon("hey carlos"))
    end

    test "sheldon not addressing carlos is not answered" do
      base = Map.merge(sheldon("hey everyone"), %{mentions: [], referenced_message: nil})
      refute Listener.addressed?(base, @carlos)
      assert Listener.addressed?(%{base | referenced_message: %{author: %{id: @carlos}}}, @carlos)
    end
  end

  # Nostrum puts the emoji straight into the URL, and Discord wants it encoded.
  test "the already-opted-in reaction is URL-encoded" do
    assert Listener.already_reaction() == "%E2%9C%85"
  end

  test "copy is verbatim" do
    assert Copy.permission_received() == "Permission received. Reading your message history now."
    assert Copy.backfill_done(4212) == "Done. Learned from 4,212 of your messages."
    assert Copy.backfill_done(1) == "Done. Learned from 1 of your messages."
    assert Copy.backfill_empty() == "Done. No past messages found, so I'll learn from new ones."
    assert Copy.not_enough() == "Not enough messages to work with yet."
    assert Copy.no_permission(5) == "<@5> hasn't given permission."

    assert Copy.nobody_opted_in() ==
             "Nobody has given permission yet. To opt in, send: hello carlos i give you permission to look at my message history"

    assert Copy.unknown_word("titans") == ~s(No messages mention "titans" yet.)
    assert Copy.cooldown() == "Try again in a few seconds."
    assert Copy.forgot() == "Done. Your messages have been deleted and I've stopped reading them."
    assert Copy.nothing_to_forget() == "I don't have any of your messages."
    assert Copy.yap_description() == "Generate a message from the group's chat"
    assert Copy.person_description() == "Use only this person's messages"
    assert Copy.about_description() == "Start with this word"
    assert Copy.forget_description() == "Delete your stored messages and stop collecting them"
  end
end

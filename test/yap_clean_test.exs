defmodule Carlos.Yap.CleanTest do
  use ExUnit.Case, async: true

  alias Carlos.Yap.Clean

  test "clean drops links, mentions and collapses whitespace, keeps custom emoji" do
    assert Clean.clean("lol  https://x.com/a <@123> look <@&9> in <#77>") == "lol look in"
    assert Clean.clean("hey <@!123> sup") == "hey sup"
    assert Clean.clean("@everyone hi @here") == "hi"
    assert Clean.clean("<:kekw:123456> titans") == "<:kekw:123456> titans"
    assert Clean.clean("<a:dance:42>") == "<a:dance:42>"
    assert Clean.clean("https://tenor.com/abc") == ""
    assert Clean.clean("   ") == ""
    assert Clean.clean("line one\nline two") == "line one line two"
  end

  test "opt_in? matches the whole phrase, ignoring case and punctuation" do
    assert Clean.opt_in?("Hello Carlos, I give you permission to look at my message history!")
    assert Clean.opt_in?("hello  carlos i give you permission to look at my message history")
    assert Clean.opt_in?("  hello carlos i give you permission to look at my message history.  ")

    refute Clean.opt_in?(
             "lol he said hello carlos i give you permission to look at my message history"
           )

    refute Clean.opt_in?("hello carlos")
    refute Clean.opt_in?("")
  end

  test "learnable? skips commands, empties and the phrase" do
    assert Clean.learnable?("fucking go titans")
    assert Clean.learnable?("<:kekw:123456>")
    refute Clean.learnable?("/yap")
    refute Clean.learnable?("!play something")
    refute Clean.learnable?("https://x.com")
    refute Clean.learnable?("<@123>")
    refute Clean.learnable?("Hello carlos i give you permission to look at my message history.")
  end

  test "normalize_word" do
    assert Clean.normalize_word("TITANS!!") == "titans"
    assert Clean.normalize_word("\"lol\"") == "lol"
    assert Clean.normalize_word("don't") == "don't"
    assert Clean.normalize_word("...") == "..."
  end

  test "clean drops bare domains" do
    assert Clean.clean("look example.com/x and www.foo.bar ok") == "look and ok"
    assert Clean.clean("meet at youtube.com now") == "meet at now"
    assert Clean.clean("e.g. this...ok") == "e.g. this...ok"
  end

  test "clean keeps ratings" do
    assert Clean.clean("that was a 8.5/10 game") == "that was a 8.5/10 game"
    assert Clean.clean("3.5/5 stars") == "3.5/5 stars"
  end
end

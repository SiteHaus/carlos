defmodule Carlos.PollerTest do
  use ExUnit.Case, async: true

  import ExUnit.CaptureLog

  alias Carlos.Poller

  test "safely logs and survives raises and exits" do
    log = capture_log(fn -> assert Poller.safely("x step", fn -> raise "boom" end) == :error end)
    assert log =~ "x step"
    assert log =~ "boom"

    log = capture_log(fn -> assert Poller.safely("y step", fn -> exit(:nope) end) == :error end)
    assert log =~ "y step"
    assert log =~ "nope"

    assert Poller.safely("ok", fn -> 1 end) == :ok
  end
end

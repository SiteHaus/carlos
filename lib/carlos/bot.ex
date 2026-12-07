defmodule Carlos.Bot do
  @moduledoc "Discord event handling: slash commands and the picks screen."
  use Nostrum.Consumer
  require Logger

  alias Nostrum.Api.{ApplicationCommand, Interaction}

  alias Carlos.{
    AppEmojis,
    Board,
    Picks,
    ScreenMessages,
    TeamLogos,
    Text,
    Yap
  }

  @commands [
    %{name: "picks", description: "Make (or view) your picks for this week's games"},
    %{name: "week", description: "See everyone's picks and scores for this week"},
    %{name: "standings", description: "Season standings: a point for each week won"},
    %{
      name: "yap",
      description: Yap.Copy.yap_description(),
      options: [
        %{type: 6, name: "person", description: Yap.Copy.person_description(), required: false},
        %{type: 3, name: "about", description: Yap.Copy.about_description(), required: false}
      ]
    },
    %{name: "forget-me", description: Yap.Copy.forget_description()},
    # Admin only (Manage Server), so it's hidden from everyone else.
    %{
      name: "unlock",
      description: "Let a player pick this week's games that haven't kicked off yet",
      default_member_permissions: "32",
      options: [%{type: 6, name: "player", description: "Who gets in late", required: true}]
    }
  ]

  # Discord interaction constants
  @command 2
  @component 3
  @reply 4
  @update_message 7
  @ephemeral 64
  # "Components V2" messages allow 40 components instead of 5 rows, which is
  # what lets a full week of dropdowns fit on one screen.
  @components_v2 32768
  @no_pings %{parse: []}

  def handle_event({:READY, data, _ws}) do
    guild_id = Application.fetch_env!(:carlos, :guild_id)
    # Yap answers messages that @ Carlos or reply to him.
    Application.put_env(:carlos, :bot_user_id, data.user.id)

    # Create-or-update each command by name. Unlike a bulk overwrite, this
    # leaves any other commands the bot already has untouched.
    for command <- @commands do
      with {:error, err} <- ApplicationCommand.create_guild_command(guild_id, command),
           do: Logger.warning("Couldn't register /#{command.name}: #{inspect(err)}")
    end

    Logger.info("Registered slash commands in guild #{guild_id}")
    remove_stale_commands(guild_id)

    AppEmojis.put_app_id(data.application.id)
    TeamLogos.sync()

    # The poller's first run can beat READY, rendering the board without logos,
    # so redraw it now that they are available.
    Carlos.Poller.sync_now()

    # Drop anything learned in channels that are (now) private.
    Task.start(fn ->
      removed = length(Yap.Channels.purge())
      Logger.info("Yap: removed #{removed} messages from private channels")
    end)
  end

  def handle_event({:INTERACTION_CREATE, i, _ws}) do
    Picks.remember_player(user_id(i), display_name(i))
    interact(i)
  end

  # Yap: chat Carlos learns from (only opted-in people's is kept).
  def handle_event({:MESSAGE_CREATE, msg, _ws}), do: Yap.Listener.message_create(msg)
  def handle_event({:MESSAGE_DELETE, %{id: id}, _ws}), do: Yap.Listener.message_delete(id)

  def handle_event({:MESSAGE_DELETE_BULK, %{ids: ids}, _ws}),
    do: Yap.Listener.messages_delete(ids)

  # Permissions may have changed: ask Discord again next time.
  def handle_event({:CHANNEL_UPDATE, _change, _ws}), do: Yap.Channels.reset()
  def handle_event({:THREAD_UPDATE, _change, _ws}), do: Yap.Channels.reset()

  # Commands Carlos used to have (the old item shop). Registering by name never
  # deletes anything, so these are removed explicitly on startup.
  @removed_commands ~w(shop market wallet top)

  @doc "Ids of the guild's commands that Carlos no longer has."
  def stale_command_ids(existing) do
    for %{id: id, name: name} <- existing, name in @removed_commands, do: id
  end

  # A failure here only leaves a dead command in the list; never crash READY.
  defp remove_stale_commands(guild_id) do
    case ApplicationCommand.guild_commands(guild_id) do
      {:ok, existing} ->
        for id <- stale_command_ids(existing) do
          case ApplicationCommand.delete_guild_command(guild_id, id) do
            {:ok} -> Logger.info("Removed old slash command #{id}")
            error -> Logger.warning("Couldn't remove slash command #{id}: #{inspect(error)}")
          end
        end

      error ->
        Logger.warning("Couldn't list slash commands: #{inspect(error)}")
    end
  end

  # Every command reply is private (ephemeral) so the channel stays clean, and
  # rerunning a command clears your previous screen of the same kind.
  defp interact(%{type: @command, data: %{name: name}} = i)
       when name in ["picks", "week", "standings"] do
    case Picks.current_week() do
      nil ->
        reply(i, "No games loaded yet. Try again in a minute.")

      week ->
        user = user_id(i)

        components =
          case name do
            "picks" -> picks_screen(user, week)
            "week" -> Text.week_card(week, Board.names(week), user)
            "standings" -> Text.standings_card(elem(week, 0))
          end

        Interaction.create_response(i, %{
          type: @reply,
          data: %{
            flags: @ephemeral + @components_v2,
            components: components,
            allowed_mentions: @no_pings
          }
        })

        ScreenMessages.replace({user, name}, i)
    end
  end

  # Yap: a remix posts publicly (never pinging anyone); reasons there isn't
  # one stay private.
  defp interact(%{type: @command, data: %{name: "yap"} = data} = i) do
    options = Map.new(data.options || [], &{&1.name, &1.value})
    person = options["person"] && to_id(options["person"])

    case Yap.Commands.yap(user_id(i), person, options["about"]) do
      {:public, text} ->
        Interaction.create_response(i, %{
          type: @reply,
          data: %{content: text, allowed_mentions: @no_pings}
        })

      {:private, text} ->
        reply(i, text)
    end
  end

  defp interact(%{type: @command, data: %{name: "forget-me"}} = i) do
    reply(i, Yap.Commands.forget_me(user_id(i)))
  end

  defp interact(%{type: @command, data: %{name: "unlock", options: [%{value: player}]}} = i) do
    player = to_id(player)

    case Picks.current_week() do
      nil ->
        reply(i, "No games loaded yet.")

      week ->
        label = Text.week_label(week)

        cond do
          # Unlocking early would let them edit each game until its own
          # kickoff while everyone else locks at the first one.
          not Picks.closed?(week) ->
            reply(i, "Picks are still open for everyone, so <@#{player}> can just run /picks.")

          Picks.submitted?(player, week) ->
            reply(i, "<@#{player}> already locked in #{label}.")

          true ->
            Picks.unlock(player, week)

            if Enum.all?(Picks.games(week), &Picks.pick_locked?(player, &1)) do
              reply(i, "Every #{label} game has kicked off.")
            else
              nudge =
                if nudge(player, week),
                  do: "Carlos DMed them.",
                  else: "Carlos couldn't DM them, so let them know."

              reply(
                i,
                "<@#{player}> can now run /picks for #{label}. " <>
                  "Each game stays open until it kicks off. #{nudge}"
              )
            end
        end
    end
  end

  defp interact(%{type: @component, data: %{custom_id: "pick:" <> game_id, values: [team]}} = i) do
    user = user_id(i)

    case Picks.make_pick(user, game_id, team) do
      {:ok, game} ->
        week = {game.season, game.season_type, game.week}
        update_screen(i, user, week)
        if Picks.submitted?(user, week), do: Board.refresh(week)

      {:error, :locked} ->
        reply(i, "Picks are locked for this week.")

      {:error, reason} ->
        Logger.warning("Bad pick #{inspect({game_id, team, reason})}")
        reply(i, "Couldn't save that pick. Try running /picks again.")
    end
  end

  defp interact(%{type: @component, data: %{custom_id: "submit:" <> rest}} = i) do
    week = rest |> String.split(":") |> Enum.map(&String.to_integer/1) |> List.to_tuple()
    user = user_id(i)

    case Picks.submit(user, week) do
      {:ok, submission} ->
        update_screen(i, user, week)
        Board.lock_in(submission, week)

      {:error, {:missing, n}} ->
        reply(i, "You still have #{n} #{if n == 1, do: "game", else: "games"} to pick.")

      {:error, :submitted} ->
        reply(i, "You already submitted your picks for this week.")

      {:error, :locked} ->
        reply(i, "Picks are locked for this week.")
    end
  end

  defp interact(_), do: :noop

  # Sent before the reply so the reply can say whether it went through
  # (DMs fail when someone has them closed).
  defp nudge(user_id, week) do
    with {:ok, dm} <- Nostrum.Api.User.create_dm(user_id),
         {:ok, _} <- Nostrum.Api.Message.create(dm.id, Text.late_nudge(week)) do
      true
    else
      error ->
        Logger.warning("Couldn't DM #{user_id}: #{inspect(error)}")
        false
    end
  end

  # Re-render the whole screen in place, so the header count and dropdown
  # defaults always match what's saved.
  defp update_screen(i, user, week) do
    Interaction.create_response(i, %{
      type: @update_message,
      data: %{flags: @components_v2, components: picks_screen(user, week)}
    })

    # Any interaction on the screen restarts Discord's 15 minute delete window.
    ScreenMessages.touch({user, "picks"}, i)
  end

  defp picks_screen(user, week) do
    games = Picks.games(week)
    picked = Picks.user_picks(user, Enum.map(games, & &1.id))
    lock = Picks.lock_at(week) |> DateTime.to_unix()
    label = "**#{Text.week_label(week)}**"
    count = "#{map_size(picked)}/#{length(games)} picked"
    locks = "<t:#{lock}:F> (<t:#{lock}:R>)"

    late? = Picks.closed?(week) and Picks.late_entry?(user, week)
    locks = if late?, do: "each game kicks off", else: locks

    {header, status} =
      cond do
        late? and not Picks.submitted?(user, week) ->
          {"#{label}: late entry, each game locks at its own kickoff. #{count}.", :open}

        Picks.closed?(week) and not late? ->
          {"#{label}: picks locked <t:#{lock}:R> (#{count}).", :locked}

        Picks.submitted?(user, week) ->
          {"#{label}: picks submitted (#{count}). You can still change them until #{locks}.",
           :submitted}

        true ->
          {"#{label}: picks lock #{locks}. #{count}.", :open}
      end

    text = %{type: 10, content: header}

    selects =
      Enum.map(games, fn game ->
        frozen? = status == :locked or (late? and Picks.pick_locked?(user, game))
        game_select(game, picked[game.id], frozen?)
      end)

    [text | selects] ++ [status_row(week, status)]
  end

  # One dropdown per game: 2 components each, so 16 games plus the header and
  # submit row stays under Discord's 40 component limit. That leaves no room
  # for a label per game, so the matchup lives in the placeholder and in each
  # option's description.
  defp game_select(game, pick, frozen?) do
    matchup = "#{game.away} @ #{game.home}"

    %{
      type: 1,
      components: [
        %{
          type: 3,
          custom_id: "pick:#{game.id}",
          placeholder: matchup,
          disabled: frozen?,
          options: [
            option(game, game.away, game.away_name, matchup, pick),
            option(game, game.home, game.home_name, matchup, pick)
          ]
        }
      ]
    }
  end

  defp option(game, team, name, matchup, pick) do
    result =
      cond do
        pick != team or game.winner == nil -> ""
        game.winner == "TIE" -> " (tie)"
        game.winner == team -> " (correct)"
        true -> " (wrong)"
      end

    # Names fill in on the next ESPN sync for games stored before names existed.
    option = %{
      label: "#{name || team}#{result}",
      description: matchup,
      value: team,
      default: pick == team
    }

    case TeamLogos.emoji(team) do
      nil -> option
      emoji -> Map.put(option, :emoji, emoji)
    end
  end

  # The bottom button doubles as a status light: blue to submit, green once
  # submitted, grey once the week locks. Button styles: 1 blue, 2 grey, 3 green.
  defp status_row({season, type, num}, status) do
    {style, label, disabled} =
      case status do
        :open -> {1, "Submit picks", false}
        :submitted -> {3, "Submitted", true}
        :locked -> {2, "Locked", true}
      end

    %{
      type: 1,
      components: [
        %{
          type: 2,
          style: style,
          label: label,
          disabled: disabled,
          custom_id: "submit:#{season}:#{type}:#{num}"
        }
      ]
    }
  end

  defp reply(i, content) do
    Interaction.create_response(i, %{type: @reply, data: %{content: content, flags: @ephemeral}})
  end

  # User options can arrive as an integer or a string id.
  defp to_id(id) when is_integer(id), do: id
  defp to_id(id), do: String.to_integer(id)

  defp user_id(%{user: %{id: id}}), do: id
  defp user_id(%{member: %{user_id: id}}), do: id

  # Server nickname, else Discord display name, else username.
  defp display_name(i) do
    (i.member && i.member.nick) || (i.user && (i.user.global_name || i.user.username)) ||
      "<@#{user_id(i)}>"
  end
end

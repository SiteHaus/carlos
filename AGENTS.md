# AGENTS.md

Guidance for AI coding assistants (and a quick tour for humans). The README covers what
Carlos does and how to set him up; this file covers how to work on the code.

## Stack

Elixir (~> 1.20) on OTP. [Nostrum](https://hexdocs.pm/nostrum) for Discord, Ecto with
SQLite (`ecto_sqlite3`), Req for HTTP. No web server and no external services besides
Discord and ESPN's public scoreboard.

## Commands

- `mix test`: the whole suite. It creates and migrates `carlos_test.db` itself.
- `mix format`, then `mix compile --warnings-as-errors`. Both must be clean.
- `iex -S mix`: run the bot locally (needs a filled-in `.env`; see `.env.example`).

## Map

- `lib/carlos/bot.ex`: slash commands, buttons and dropdowns, gateway events.
- `lib/carlos/picks.ex`: the pick'em rules: weeks, locking, submissions, grading, standings.
- `lib/carlos/espn.ex`: parses ESPN's scoreboard into games.
- `lib/carlos/poller.ex`: every few minutes syncs ESPN, then posts recaps, the leaderboard
  and the board. It works from database state, so it catches up after downtime.
- `lib/carlos/board.ex`: the public picks board in the pick'em channel.
- `lib/carlos/text.ex`: every pick'em message Carlos renders (Discord components v2).
- `lib/carlos/schemas.ex`: all Ecto schemas.
- `lib/carlos/yap.ex` and `lib/carlos/yap/`: Yap, the Markov-chain chat feature.
  `chain.ex` and `model.ex` generate text, `parrot.ex` rejects copies of real messages,
  `listener.ex` decides what gets learned, `channels.ex` decides which channels are public,
  `backfill.ex` reads old history, `copy.ex` holds every fixed line Yap says.

## Rules of the domain

- A week is the tuple `{season, season_type, week}` (season_type 1 pre, 2 regular, 3 post),
  because playoff weeks restart at 1.
- A week locks at its first kickoff, or as soon as any game has started, and never reopens.
  Admins can `/unlock` one player who missed the lock; then each game locks at its own
  kickoff for them (`LateEntry`).
- Only submitted picks count. Picks without a submission are ignored everywhere.
- Before the lock, nobody sees anyone else's picks.
- Cancelled or postponed games (ESPN `post` with `completed: false`) have no winner.
- Messages Carlos posts must never ping anyone (`allowed_mentions: :none`).

## Privacy (Yap)

Yap stores real people's chat, so these are hard rules:

- Only people who said the opt-in phrase are learned from; everyone else's messages are
  never stored. `/forget-me` deletes everything for that person.
- Only public channels (not hidden from @everyone). Anything learned in a channel that
  later turns private is deleted on startup. When Discord can't be asked, learn nothing
  and delete nothing.
- Bots are never learned from.
- Output that copies a real message too closely, or replays chat word for word, is
  thrown out.

## Conventions

- Tests never talk to Discord. Modules that call Discord take their Discord functions as
  arguments or options (for example `fetch:`, `visibility:`, `learn:` in `Yap.Backfill`),
  and tests pass stubs. Follow that pattern for new code.
- Write the failing test first for bug fixes and new behavior.
- Player-facing wording: Carlos's remixes are unhinged, but fixed lines are plain. Agree new
  lines with the maintainers before adding them.
- Keep docs (README, moduledocs) in sync with behavior when you change it.

## Don'ts

- Never commit `.env` (the bot token) or any `*.db` file (it holds people's chat).
- Never edit or delete an old migration, and never drop the old tables. Add a new
  migration instead (see "Old tables" in the README).
- Never run a second copy of the bot against a token that's already running somewhere.
  Use your own test bot and server for development.

# Service

Carlos runs on the VM as the `carlos` systemd service ([`deploy/carlos.service`](../deploy/carlos.service)).
It starts on boot, restarts whenever it exits, and logs to journald.

**Use the test bot token until cutover.** Two copies on one token means double replies.

## Install

1. Check `/opt/carlos/.env` has the test `DISCORD_TOKEN`, its `GUILD_ID` and `RECAP_CHANNEL_ID`,
   and `DATABASE_PATH=/var/lib/carlos/carlos.db`. Use plain `KEY=value` lines (no `export`,
   no comments after a value).
2. Build the release as the carlos user, with mise's Elixir on the path:
   ```sh
   sudo -iu carlos
   cd /opt/carlos
   git pull
   mix deps.get --only prod
   MIX_ENV=prod mix release --overwrite
   exit
   ```
3. Install and start:
   ```sh
   sudo cp /opt/carlos/deploy/carlos.service /etc/systemd/system/
   sudo systemctl daemon-reload
   sudo systemctl enable --now carlos
   ```

## Verify

```sh
systemctl status carlos
journalctl -u carlos -n 50 --no-pager

# Crash: should come back with a new PID
systemctl show -p MainPID --value carlos
sudo systemctl kill -s KILL carlos
sleep 15; systemctl show -p MainPID --value carlos

# Clean exit: should also come back
sudo systemctl kill -s TERM carlos
sleep 45; systemctl is-active carlos

# Boot
sudo reboot
# reconnect, then:
systemctl is-active carlos
```

## Day to day

- Follow logs: `journalctl -u carlos -f`
- Stop / start: `sudo systemctl stop carlos`, `sudo systemctl start carlos`
- After an `.env` change: `sudo systemctl restart carlos`
- The restart delay grows with repeated restarts, up to 5 minutes.
  `sudo systemctl stop carlos && sudo systemctl start carlos` resets it.

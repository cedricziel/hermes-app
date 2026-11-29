---
name: verify
description: Use before opening a PR that changes connection, sign-in, API, gateway or chat behaviour in hermes-app, or when asked to certify a change against a real backend in a Linux cloud container — runs the contract tests against a throwaway Hermes at the pinned revision and drives the real Linux app (sign in, send a prompt, see the reply) under Xvfb, then cleans up everything.
---

# Verify against throwaway instances (Linux)

`scripts/verify.sh` certifies a change against real, disposable instances in
one command. It runs on Linux, including a cloud container (root, no Xcode,
no Android SDK, no devices). On a Mac use `verify-in-app`, which runs the
macOS app and covers the native features this cannot.

| Where you are                                  | Use                                                           |
| ---------------------------------------------- | ------------------------------------------------------------- |
| Linux, cloud container, CI-like box            | this skill (`scripts/verify.sh`)                              |
| Mac, native UI, menu bar, iOS simulator, watch | `verify-in-app`                                               |
| Bot Screen (`display.*`)                       | `verify-bot-screen`                                           |
| Bot Mode hosted rooms in depth                 | `verify-bot-mode-contract` (its contract test also runs here) |

## When

Before every PR that changes connection, sign-in, API, gateway or chat
behaviour, after `dart format`, `flutter analyze` and `flutter test` pass.
UI-only changes are checked in the Widgetbook catalog (`component-catalog`)
and the workflow screenshots (`workflow-screenshots`); run `verify.sh app`
too when the change touches sign-in or the chat screen. Put the final lines
of the run in the PR body.

## Commands

```bash
scripts/verify.sh            # both tiers (about 5 min warm, 10 cold)
scripts/verify.sh contract   # backend + contract tests only
scripts/verify.sh app        # backend + app only
scripts/verify.sh clean      # sweep runs left by a verify.sh killed with SIGKILL

scripts/verify.sh launch-profile                    # only the launch-profile step (profile `launchprof`)
scripts/verify.sh contract --launch-profile NAME    # contract tier, then the launch-profile step
scripts/verify.sh all --launch-profile NAME         # contract, launch-profile, app
```

The launch-profile step is a probe, not a gate: `all` and `contract` run it
only when `--launch-profile NAME` is given, and without it the steps are
exactly those above. **It is red on main until the launch-profile fix lands;
it is the fix's proof.** Do not add it to a PR's required checks before then.
NAME is a Hermes profile name (lowercase letters, numbers, `-` and `_`, at most
64) that Hermes does not reserve: not `default`, `hermes`, `test`, `tmp`,
`root`, `sudo` or the name of a hermes subcommand (`status`, `config`, ...);
`scripts/profile-names.sh` has the list, read from `hermes_cli/profiles.py` at
the pinned revision.

Exit 0 and `[verify] verify all passed` (printed last, after cleanup) mean
every tier passed and nothing of the run survived. Screenshots
and logs are in `build/verify/<time>-<id>/` (not committed): read
`shots/*.png` with the Read tool. First time in a container, install the
packages in [reference.md](reference.md#packages) (one `apt-get` line). Run `flutter pub get`
once beforehand (Flutter runs with `--no-pub`). The first run needs network
access to GitHub, npm and PyPI to install Hermes (cached afterwards) and
builds the Linux app from scratch. `build/verify/` keeps the newest ten runs.

## From a Mac

`verify.sh` refuses to run on macOS (`this runs on Linux`). To run it from a
Mac, use an Ubuntu 24.04 container (Docker, Colima or similar) with about 8 GB
of memory, plus the packages in reference.md, Node 22 included.

1. Start the container, then install the packages and Node 22 in it.
2. Copy the commit in: `git archive -o src.tar HEAD`, `docker cp src.tar
   <container>:/work/`, then `tar -x` it there. A bind mount of the repo or of
   the script by path did not work.
3. In the container, run `flutter pub get`, then `scripts/verify.sh`.

`verify-in-app` stays the path for the native macOS app.

## What each tier proves

1. **Backend.** `scripts/install-hermes.sh` installs Hermes at
   `openrpc/HERMES_REF` (resolved by `scripts/hermes_contracts.py resolve`)
   as `real-backend-contract.yml` does, into `~/.cache/hermes-agent/<sha>`
   (code only, reused). Each run then starts dashboards through
   `scripts/dev-backend.sh` with their own HERMES_HOME and HOME in a temp
   dir, on an OS-assigned port, and checks the PID it recorded runs on that
   home.
2. **Contract** (`contract`): `test/real_backend_contract_test.dart`,
   `test/bot_mode_chat_contract_test.dart` and
   `test/bot_mode/group_protocol/real_groups_contract_test.dart` against a
   no-auth loopback backend, with `HERMES_DEV_MODEL_CALLS`,
   `HERMES_DEV_TELEGRAM_PAIRING` and `HERMES_DEV_BOT_SCREEN` unset. Proves
   the generated client, the lenient repositories and the gateway still match
   the pinned backend, including free scripted-model turns. Skipped tests
   prove nothing; say so. They are the paid-model, Telegram, Bot Screen and
   files-root checks, and the ones that need a provider on the default
   profile (`approval.pending` there, a profile's own default model): the
   contract backend has none, as in CI.
3. **App** (`app`): `flutter test -d linux integration_test/verify_flow_test.dart`
   builds and runs the real app under its own Xvfb display, a private D-Bus
   session with an unlocked throwaway gnome-keyring (and a stand-in
   NetworkManager on a private system bus), and an isolated
   HOME/XDG. The backend has the password gate on (synthetic user, random
   password per run) and a scripted model (`scripts/verify_scripted_model.py`,
   fixed reply, no key). The app signs in through its real RFC 8252 loopback
   - PKCE flow: `scripts/verify_browser.py`, registered as the http handler,
     plays the browser. Then it sends a prompt and waits for the reply, checks
     the header offers no call (calls are off by default off iOS), turns on
     Voice calls through the account menu's switch, opens
     the voice call from the header (a dialog over the chat on Linux, with its
     readiness checks run against the backend; nothing is started, the
     container has no audio device) and closes it with Escape, and opens the
     Server screen from the account menu. Screenshots: `01-sign-in`,
     `02-signed-in`, `03-reply`, `04-voice-call`, `05-server`. The first run
     after `flutter_soloud` changes compiles SoLoud through `dart run`'s build
     hook (a minute or two), which the stand-in NetworkManager's wait allows
     for.

4. **Launch profile** (`launch-profile`, or `--launch-profile NAME` on `all`
   and `contract`): `test/launch_profile_contract_test.dart` against a
   backend of its own, started as `hermes -p NAME dashboard`
   (`scripts/dev-backend.sh start --launch-profile NAME --sticky-profile
   other-launch-profile`), so `GET /api/profiles/active` answers
   `current: NAME` while a third profile is the sticky `active` one. Proves
   that a chat with no profile of its own is read, written and shown for the
   server's launch profile (`current`) on every surface, never `default` and
   never the sticky one. Red on main until the fix lands; it is the fix's
   proof, so it is an opt-in step, not part of `all`. Each surface is driven through the app's own
   repository or controller code on the real generated client and Dio (the
   gateway ones through the real socket), with a recorder of the `profile`
   each request names; a failing run prints a table of surface to profile
   sent. The surfaces and the code each drives: Chat (`ChatController.loadThreads`
   with no profile: the session list and the profile it settles on), Bot
   Screen (`BotScreenController(profile: botScreenProfileFor(chat.profile))`,
   `display.status`; `botScreenProfileFor` is what `ChatScreen._syncBotScreen` calls),
   Files (`HermesFilesRepository(profile: filesProfileFor(chat.profile))`,
   the function `openFiles` calls), Workspaces
   (`ChatController.workspaceCatalog()`), background refresh
   (`withHeadlessHermes` + `HeadlessHermes.refreshSnapshot`: the profile the
   snapshot names), Memory (`MemoryDestination(profile: chat.profile)` in a
   widget test, with a recording gateway transport so the proposals commands
   are checked too) and Tools (`ToolsAvailability` seeded with
   `serverDefaultProfile`, as `AppShell` does, then `toolsProfileFor`, which
   `ChatScreen._openTools` calls). Files and Tools go through functions the
   screens call, so the test follows the app. Memory passes `chat.profile` the
   way the sidebar entry does, copied by hand: the screen needs a whole app
   around it, so when `ChatScreen` changes what it passes, change the test with
   it. The test is read only except for the transient gateway
   sessions the Memory commands open. Without `HERMES_DEV_URL` and
   `HERMES_DEV_LAUNCH_PROFILE` the test skips (CI sets neither), and by hand:

   ```bash
   scripts/dev-backend.sh start --launch-profile launchprof --sticky-profile stickyprof
   HERMES_DEV_URL=$(scripts/dev-backend.sh url) HERMES_DEV_LAUNCH_PROFILE=launchprof \
     flutter test test/launch_profile_contract_test.dart
   scripts/dev-backend.sh stop
   ```

   `hermes -p NAME dashboard` (the flag goes before the subcommand) is what
   sets the launch profile: it points the dashboard's `HERMES_HOME` at
   `<home>/profiles/NAME`, so `/api/status` reports that folder as
   `hermes_home`, while the process environment still names `<home>`.
   `hermes profile use` writes the sticky `active_profile` file in `<home>`
   and does not move a running dashboard, which is what keeps the two apart.
   `dev-backend.sh` takes these as flags only (no environment variables, so
   the test's `HERMES_DEV_LAUNCH_PROFILE` never reaches it). The state
   directory outlives a run, so a start reuses a profile that is there and
   removes `active_profile` unless `--sticky-profile` is given: a plain start
   after a launch-profile one launches the default profile again. Before any
   `hermes` call or write it takes an allowlist for the state directory and an
   ambient `HERMES_HOME`, because Hermes expands `~` and `$VAR` in them and bash
   keeps a leading `//`: only a canonical absolute path passes (one leading `/`,
   no `//`, no `.` or `..` segment, no `~`, `$`, backtick, control character or
   trailing `/`), and the resolved path, symlinks followed, must pass the same rule (a symlink to a directory literally named `$X` is refused, since Hermes would expand it) and must not be at or
   under a real home's `.hermes` or `.hermes<anything>` (`$HOME` and the passwd
   entry; compared ignoring case, for case-insensitive volumes), nor under an
   ambient `HERMES_HOME`. It also refuses a caller's `HERMES_DATA_DIR_SUFFIX`
   (it moves Hermes' default home to `~/.hermes<suffix>`), a run whose home it
   cannot tell (HOME unset and no passwd entry), and any symlink, and any file
   with more than one hard link, anywhere in the state directory (it outlives a
   run, and Hermes writes through such a link into wherever it points: a linked
   `state.db` or `config.yaml` reaches the real home). That is one `find` over
   the whole tree, before and after the directories are made, and the message
   names the first offender. It refuses when any directory in the tree is not
   readable and searchable by the user, or when `find` fails for any reason (a
   missing or broken `find`, a read error): only a `find` that succeeded is
   believed, and its error is in the message. All of that is exit 3, before any write or
   `hermes` call; every later path is the resolved one, and `verify.sh` applies
   the canonical-path and real-home rules to its temp root. Limits: a bind mount
   of `~/.hermes` is not detected (nothing compares devices or inodes), so
   don't point the state dir into one; a live process that plants a link
   between the check and the start is outside the threat model; and a `find`
   that exits 0 but lies is not defended against (a hostile PATH could shadow
   `hermes` itself). The check writes no temp file: `find`'s output is read into
   a variable.

   Which `HOME` a `hermes` call gets: the profile commands of a launch-profile
   start and its dashboard run with `HOME=$STATE_DIR/userhome` (and without
   `HERMES_DATA_DIR_SUFFIX` and `SUDO_USER`, which would name another user's
   home), so no profile alias lands in the real `~/.local/bin`. **A
   launch-profile backend therefore does not see the file-based logins of the
   real HOME** (`~/.claude/.credentials.json`, `gh auth token`, `~/.codex`), and
   its providers do not show as signed in from them. A plain start's dashboard
   keeps the caller's `HOME`, exactly as before, so Hermes can still borrow those
   logins. A plain start is kept from the real Hermes home by the canonical
   absolute paths, the resolved `.hermes*` check, no symlink or hard link
   anywhere in the state dir, and dropping `HERMES_DATA_DIR_SUFFIX` and
   `SUDO_USER`, not by a throwaway `HOME`.
   `verify.sh` runs every backend on a throwaway `HOME`, as always.
   `scripts/test_dev_backend.py` (run by CI's `unittest discover`, no network or
   `hermes`) checks all of it with a stand-in `hermes` and a fake HOME: one test
   per spelling and symlink that once got past, and a property test over
   generated spellings.

**Not proven here:** a call's audio on any platform (no device in the
container, so recording, playback, echo and focus are unverified), and anything native outside Linux desktop: iOS, macOS,
Android, Windows builds and behaviour; notifications, Home Screen widgets,
Live Activities, the watch, Siri/App Intents, Spotlight, share extensions,
App Lock biometrics, Keychain behaviour, the menu bar. OIDC sign-in (only the
password provider runs), real model output, Telegram pairing and the Bot
Screen. The Tools list (its sidebar entry sits under "More", whose expanded section overflows the 720px window by 1px and fails the test). Visual polish at phone width (the window is desktop-sized). Use
`verify-in-app` on a Mac, `verify-bot-screen`, or say plainly in the PR that
it was not checked.

## Adding a check

The PR that adds or changes behaviour in the areas above adds its check here,
in the same PR:

- API or gateway shape: a test in `test/real_backend_contract_test.dart`
  (skips without `HERMES_DEV_URL`), or a new `*_contract_test.dart` added to
  `run_contract` in `scripts/verify.sh`.
- A user flow: a `testWidgets` in `integration_test/verify_flow_test.dart`
  (or a new step with its own `shot(...)`). Keep it free: scripted model
  only, synthetic data only.
- Backend setup it needs (config, a second profile, a different model
  script): in `start_backend`/`run_app`, written into the run's temp home.

Then add a row to "Covered behaviour" below and run `scripts/verify.sh` twice.

## Reading failures

- `missing tools: ...`: install the packages in reference.md.
- `backend <name> did not start`: the dashboard log tail is printed above it;
  `build/verify/<run>/<name>-dashboard.log` has all of it.
- Contract failures: `contract-test.log`. A shape change in the pinned
  backend is a real finding; do not loosen the test to pass.
- App failures: `app-test.log` names the step (`sign-in did not finish`,
  `reply did not arrive`) and lists the visible texts. `browser.log` shows
  whether the stand-in browser was invoked and what the dashboard answered.
- More in [reference.md](reference.md#troubleshooting).

## Isolation and cleanup rules

- Every instance lives in `/tmp/hermes-verify.XXXXXX` (outside the working
  tree; the script refuses otherwise): backend homes, the backend's HOME
  (profile aliases land there, not in `~/.local/bin`), app HOME and XDG dirs,
  keyring, logs. Ports are OS-assigned, the X display is picked by Xvfb.
- Credentials are synthetic and new per run; nothing real is read, and the
  password is never printed or put on a command line. Never put a real key
  or account in.
- The script re-runs itself from an allowlisted environment (paths, locale,
  proxy and CA settings, package-manager locations, its own options) and
  refuses to start, or to keep a backend, with anything that looks like a
  token or key (`*TOKEN*`, `*_KEY`, `AWS_*`, `GH_*`, provider names…). A
  cloud session's own `GH_TOKEN` or AWS keys never reach Hermes, which would
  otherwise offer them as model providers.
- Never point anything at the real `~/.hermes`; never run
  `hermes dashboard --stop`; never `pkill -f` broad patterns.
- On any exit (pass, fail, Ctrl-C, TERM) the trap stops the backends by their
  recorded PIDs, kills the run's processes (those carrying this run's
  `HERMES_VERIFY_RUN` marker, plus their descendants and the members of the
  sessions the run created, started after the run began: Hermes scrubs the
  environment of some children), and deletes the temp dir. After SIGKILL no
  trap runs: the next `verify.sh` (or `verify.sh clean`) sweeps runs whose
  owner is gone. `clean` touches only real directories you own, never a
  symlink's target.
- One run per checkout at a time (a lock on `build/verify/.lock` refuses a
  second): runs share `build/linux` and the mimalloc seed. For a second run in
  parallel, use another worktree.
- The Linux build can rewrite tracked `linux/flutter/generated_plugin*`
  files: check `git status` and `git restore` them.
- The first run installs Hermes with upstream's pinned `pnpm` steps, which run
  third-party install scripts (as root in a container), as CI does.
- If isolation is unavailable (no `/proc`, cannot write `/tmp`, not Linux),
  do not run it; use `verify-in-app` on a Mac or report the check as not run.

## Covered behaviour

| Behaviour                                                                                                                                                                                                     | Tier     | Check                                                                                                                                                |
| ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | -------- | ---------------------------------------------------------------------------------------------------------------------------------------------------- |
| REST shapes the app reads (status, sessions, profiles, config, skills, plugins, MCP, memory, kanban, cron…)                                                                                                   | contract | `test/real_backend_contract_test.dart`                                                                                                               |
| Gateway JSON-RPC: session create/resume, prompt, an approval answered (Allow once), branching, on a scripted-model profile                                                                                    | contract | same file, scripted-model group                                                                                                                      |
| Gateway socket dropped mid-turn (turn survives, replay by seq, `active_list`, undo busy, grace reap) and the backend restarted by `term` or `kill` (old runtime ids 4001/4007, epoch change, `auto_continue`) | contract | `test/gateway_reconnect_contract_test.dart`, on a backend of its own (`HERMES_DEV_RESTART_SCRIPT`, written by `run_reconnect_contract`); about 1 min |
| Bot Mode chat registry, hosted group send/replay/stop/disband                                                                                                                                                 | contract | `test/bot_mode_chat_contract_test.dart`, `real_groups_contract_test.dart`                                                                            |
| Connect to a password-gated server from `HERMES_SERVER_URL`                                                                                                                                                   | app      | `verify_flow_test.dart` step 1                                                                                                                       |
| Password sign-in via loopback + PKCE, session stored in secure storage (keyring)                                                                                                                              | app      | step 2                                                                                                                                               |
| Send a prompt, receive the streamed reply in the chat                                                                                                                                                         | app      | step 3                                                                                                                                               |
| Server screen: account menu, Server, status read from the dashboard (headline card and gateway state row render, no read-failed or loading state)                                                             | app      | step 4 (`04-server`)                                                                                                                                 |
| A chat with no profile names the server's launch profile (not `default`, not the sticky one) on the chat list, Bot Screen, Files, Workspaces, background refresh, Memory and Tools. Red on main until the fix lands; the fix's proof | launch-profile | `test/launch_profile_contract_test.dart` (opt in: `launch-profile` or `--launch-profile NAME`) |

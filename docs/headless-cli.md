# Run Zyn AI from scripts and CI

The `zynai` command can drive a running workspace with no screen: this computer's, or a remote one. You can sign in, give a bot a job, wait for it, apply a team file, export the results, and branch on an exit code. Every command can print one JSON document.

The command line is not published to npm. From a checkout, run `pnpm install` once, then type `pnpm zynai ...` wherever this page says `zynai` (the `zynai` script in `package.json` is `node --experimental-strip-types server/zynai.ts`).

A first run, start to finish:

```sh
zynai serve --no-pair &
zynai engine set claude --key-env ANTHROPIC_API_KEY
zynai team apply launch-room.yaml
zynai run "Room Lead" "Rehearse the launch of https://example.com" --export ./rehearsal
```

`run` prints progress, then the final reply and the files it links to, and writes everything to the export folder.

## Sign in once

```sh
zynai login                              # the app on this computer
zynai login https://zynai.example.com   # a Cloud or another server
```

A person has to allow the terminal. Nothing gets in for free.

- On this computer the app shows a card titled "A terminal is asking to control Zyn AI". The terminal prints a short code that matches the one on the card.
- For a Cloud or another server, your browser opens that server's page with the same card.
- On a server you started with `zynai serve`, a command on the same computer is treated as its owner, and signs in with no card.

The sign-in lasts 30 days without use and renews each time you use it (`ZYNAI_SESSION_TTL_DAYS`, default 30, read in `server/sessions.ts`). It is kept in the macOS Keychain or, on Linux and Windows, in a private file under `~/.config/zynai/` (`XDG_CONFIG_HOME` is honoured, see `server/headless/saved-servers.ts`). It is never printed and never taken on the command line. It is sent only to the exact address it was made for.

`--scope all` (the default) gives full control. `--scope chat` gives chat only.

| Command | What it does |
| --- | --- |
| `login [SERVER] [--scope chat] [--name NAME]` | Signs this terminal in. |
| `logout [NAME]` | Ends the sign-in on the server and removes it here. |
| `whoami` | Shows which server commands go to, and who you are there. |
| `servers` | Lists the servers you signed in to. A `*` marks the current one. |
| `use NAME` | Makes a saved server the current one. |

Inside a bot's own shell, the command acts as that bot. It never uses your saved sign-in, and `login` is refused there (`server/headless/bot-shell.ts`). This is not a wall against a bot that has Full access, because that bot runs as you.

## Which workspace, and as whom

A command picks its server in this order:

1. `--url URL` or `ZYNAI_URL`. HTTPS works anywhere. Plain `http` works only on this computer or a private network: a LAN address, a Tailscale `100.x` address or `*.ts.net` name, or a `*.local` name.
2. `--port N` or `ZYNAI_PORT`.
3. The server you signed in to with `login`.
4. The usual local ports, 8799, 18799 and 28799 (`LOCAL_PORTS` in `server/headless/client.ts`).

Without a sign-in, a command on this computer can read from the desktop app (bots, status, messages, export, events). Every change is refused until you run `zynai login`. A server started with `zynai serve` treats a command on its own computer as the owner.

### Tokens for CI

A CI job cannot press Allow. Give it a token instead:

```sh
zynai connect https://zynai.example.com --code 7KQ2-M9XD-H4TP --out ~/.zynai-token
zynai doctor --url https://zynai.example.com --token-file ~/.zynai-token
```

`connect` also accepts the whole pair link, such as `https://zynai.example.com/pair#code=...`. Make the code in Settings > Devices (the page is titled "Devices"), or on a server with `zynai pair`. A code works once. `pair --ttl` sets how long it lasts, up to 24 hours. `pair --phone` makes a chat-only code. On a server started with `zynai serve`, `connect` makes the code itself, and `--client` gives chat without settings.

The token is written to a file only you can read and is never printed. Pass it with `--token-file FILE` or `ZYNAI_TOKEN`. There is no `--token` flag, because command lines can be read by other users. A token is never sent while the command is still looking for a server, so always name the server.

To mint a token on a server you already control:

```sh
zynai token create "Nightly CI" --scope client --expires 90d --out ci-token
zynai token list
zynai token revoke ID
```

- `--scope` is `client` (the default: chat and approvals, no settings) or `admin`.
- `token list` shows each token's name, scope, end date and last use, never the token.
- Sessions made by `login` and `connect` renew for up to 180 days (`ZYNAI_SESSION_MAX_DAYS`). Access tokens never renew, and `--expires` cannot go past the server's session limit.
- `zynai devices` lists paired devices, and `zynai devices revoke ID` signs one out.

## Output and exit codes

Without `--json`, commands print plain lines. With `--json` they print exactly one JSON document on standard output, failures included: `{ok: false, error, hint, exitCode}`. Progress goes to standard error as one JSON object per line, and `--quiet` drops it. Secrets are hidden everywhere.

Durations are written as `90`, `90s`, `5m`, `2h` or `30d`.

| Exit | Meaning |
| --- | --- |
| 0 | Done. |
| 1 | Failed, stopped or stalled, or the answer was no. |
| 2 | Usage error, or a script left out `--yes`. |
| 3 | Someone must answer (a question or an approval card). |
| 4 | Needs a login. For `run` and `wait`, also a timeout (the work keeps running). |
| 5 | Not allowed, unreachable, or the server is too old. |
| 6 | Busy or a conflict. For `team apply --check`, changes were found. |
| 7 | Not found. For `doctor --host`, the machine is missing something. |
| 8 | `doctor --data` found a problem it did not fix. |
| 130 | Ctrl-C (the work keeps running). |

## Commands

`TARGET` is a bot or room by name or id, or `--bot ID`, `--channel ID` or `--thread ID`. `--task ID` picks one conversation. `BOTS` is names or ids, `--team NAME` or `--all`. Message text is the next word, `--text TEXT`, `--message-file FILE`, or `-` for standard input.

| Command | What it does |
| --- | --- |
| `doctor [--wait 2m]` | Checks the server answers, its version, who you are and when your session ends, that an engine is ready, and whether bots have a browser. |
| `doctor --host` | Checks a Linux machine before you install a server. See below. |
| `doctor --data [--fix] [--data-dir DIR]` | Checks a data folder with no server running. See [self-hosting.md](self-hosting.md). |
| `status` | Every bot at a glance. |
| `bots`, `channels`, `models` | Lists bots, rooms, and the models each engine offers. |
| `bots get BOT` | One bot in detail. |
| `bots delete BOTS` | Deletes bots with their conversations and files. |
| `bots pause BOTS` / `bots resume BOTS` | Pauses or resumes. With `--team`, pauses the team itself. |
| `stop BOTS` (or `bots stop`) | Stops work now. Pauses nothing. |
| `threads list\|clear\|delete\|archive\|unarchive BOT [THREAD...]` | Manages a bot's conversations. |
| `messages TARGET [--limit 30]` | The latest messages (1 to 200). |
| `send TARGET TEXT [--task new\|current\|ID] [--title T] [--send-id ID] [--dry-run]` | Sends one message and returns at once. |
| `send-channel ROOM TEXT` | Like `send`, for rooms only. |
| `run`, `wait` | Give a job and wait for it. See below. |
| `interrupt TARGET [--tree]` | Presses Stop. |
| `export`, `events` | Write results, or stream events. See below. |
| `team apply FILE`, `team export` | Apply or write a team file. |
| `engine set`, `engine list` | Engine keys with no screen. |
| `connect [URL]`, `token create\|list\|revoke` | Tokens for scripts. |
| `new-bot NAME [--title T] [--team T] [--model INSTANCE/MODEL \| --instance I --model M] [--effort E]` | Makes a bot. |
| `new-channel NAME --members A,B [--team T]` | Makes a room. |
| `set-model BOT --model INSTANCE/MODEL [--effort E] [--task ID]` | Changes a bot's model, or one conversation's. |
| `edit BOT --message ID TEXT [--task ID]` | Rewrites an earlier message. The bot answers again from there. |
| `mcp` | Serves Zyn AI as an MCP server on standard input and output. See [mcp-server.md](mcp-server.md). |

The shell on a shared server may not hold a session. For example `docker compose exec zynai zynai doctor` runs inside the Compose service, which is named `zynai` in `compose.yaml`. With no session, `doctor` can only learn how many engines are ready, through `GET /api/health/engines`.

### Sending safely

`send` returns at once, to the conversation the bot or room has open. `--task new` starts a new conversation, titled by `--title` or the first line of the message.

To make retries safe, pick one `--send-id` per piece of work. Retry with the same caller, bot or room, message and ID. `send --task new` and `run` reuse the conversation they made, even after a server restart. If an older server makes the conversation without recording the ID, the command stops before sending. Retry with the `--task ID` it prints and the same `--send-id`.

### Destructive commands

`bots delete`, `threads clear`, `threads delete` and `stop --all` first print exactly what they will touch, then ask. A script passes `--yes`, or the command exits with 2. `--dry-run` only prints the list. They need a named server: the one you signed in to, or `--url` or `--port`. No flag skips a permission or an approval.

```
$ zynai bots delete --team QA --dry-run
Would delete 3 bots on "Staging" (http://127.0.0.1:8799), with their conversations and files:
  Checker (a1b2c3), team QA
  Scout (d4e5f6), team QA
  Triage (0718ab), team QA
Nothing was changed (--dry-run).
```

## Check a Linux machine before installing a server

`zynai doctor --host` (code: `server/headless/host-doctor.ts`) looks at a Linux machine and changes nothing. On macOS and Windows it says it checks Linux servers and exits 7.

| Check | Result |
| --- | --- |
| System | Ubuntu 24.04, Ubuntu 22.04 and Debian 12 are tested. Others give a warning. |
| Architecture | x86_64 passes. arm64 warns: the server runs, but a self-hosted Team server is x86_64 only. Anything else fails. |
| Docker or Podman | The daemon must be reachable. |
| Unprivileged user namespaces | Looks at AppArmor's `kernel.apparmor_restrict_unprivileged_userns`, `unprivileged_userns_clone` and `max_user_namespaces`, and gives the fix commands. |
| seccomp, cgroup v2 | Must be available. |
| Disk for the data folder | Fails under 10 GB and warns under 100 GB for a Team server. The folder is `--data-dir`, else `ZYNAI_DATA_DIR`, else `~/.zynai`. |
| Disk encryption | A warning, with LUKS advice. |
| CPUs and memory | Fails under 2 GB. Warns under 4 CPUs or 8 GB for a Team server. A team of 20 needs 8 CPUs and 16 GB. |
| Server port | `--port`, else `ZYNAI_PORT`, else 8799. |
| Ports 80 and 443 | A failure when taken and you pass `--domain HOST`. Otherwise a warning. |
| Clock | Signed requests allow 300 seconds of drift from network time. |

On a server that runs Zyn AI's connector, it also runs `docker exec zynai-connector zynai-connector probe --json` and lists any failures. The home runs under its own AppArmor profile, so the server-wide switch can stay on.

A problem exits with 7 and prints `fix:` on the next line. Warnings do not fail. With `--json` the document is `{ ok, problems, warnings, checks: [{id, status, message, fix}] }`.

```
ok    Ports 80 and 443 are free
ok    Clock is within 1 s of network time (signed requests allow 300 s)
FAIL  4 GB free for /srv/zynai
      fix: free some space: the server needs at least 10 GB
1 problem.
```

The exact wording of the lines depends on the machine.

## Run a job and wait for it

```sh
zynai run "Room Lead" --message-file brief.md --timeout 45m --on-input exit --export ./out
```

`run` starts a new conversation (titled by `--title`, or the first line), unless you pass `--task current` or `--task ID`. It sends the message once and waits for the whole job: the bot's turn plus every piece it handed off, all the way down. The first progress line names the conversation and a `since` time, so you can come back with `zynai wait --thread ID --since MS`.

| Option | Values |
| --- | --- |
| `--wait` | `job` (default), `turn` or `none`. |
| `--on-input` | `exit` (default, exit 3), `wait` or `stop`. |
| `--on-timeout` | `leave` (default) or `stop`. |
| `--strict` | Exit 1 if any teammate's part failed. |
| `--export DIR` | The folder must be new or empty, and is checked before anything is sent. `--force` allows a non-empty one. |
| `--timeout` | Default 30m. |

Teammates that only send a one-way notice, and teammates still working after a stop, do not hold the job open. A message that no turn ran for ends with `state: idle` and exit 1. That happens, for example, when a room answers only mentions and the message names nobody, or when a queued message was removed.

`--json` carries a `state` (`completed`, `idle`, `needs-input`, `failed`, `stalled` or `timed-out`), the job tree, the final reply and the linked files. `status` keeps the older MCP words: "settled" means the conversation stopped working, and a failed lead is settled with state `failed` and exit 1.

`wait TARGET` takes the same options, plus `--for job|turn` and `--since MS`. If nothing is running it exits 0 at once, unless `--since` shows the work ended meanwhile. Dropped server connections are retried until the timeout. A refusal, such as an expired token, ends with exit 5.

Stopping (`interrupt --tree`, `--on-input stop` or `--on-timeout stop`) presses Stop in the job's conversation and in every teammate conversation that still holds part of it. The result lists the teammate tasks that were at work, under `stopped` (or `teammates` for `interrupt --tree`).

Waiting happens on the server. `GET /api/threads/:id/job` returns the job, and `wait=MS&version=V` holds the request until it changes (`server/routes/jobs.ts`).

## Export the results

```sh
zynai export "Room Lead" --out ./rehearsal
zynai export --thread ID --out DIR --root ROOT_ID
```

The folder gets:

- `manifest.json`: what was written, and what was skipped and why.
- `job.json`: the job tree.
- `transcripts/`: a `.json` and a `.md` for each conversation, with secrets removed, at most 2,000 messages each.
- `files/`: files linked or attached by replies.
- `screens/`: screen captures.

Each file is fetched under its reply's own permission. Links outside that conversation's folders are skipped and listed in `manifest.json`. A linked folder brings its direct files.

The limits are `--max-files 200`, `--max-screens 100` and `--max-bytes 500MB` (counted on bytes written). `--since MS` limits the export to newer messages. A folder that is not empty is refused unless you pass `--force`, which replaces what an earlier export wrote: the files its `manifest.json` lists are removed first, and nothing else is touched.

## Stream events

```sh
zynai events --job 3f2a... --until-settled > events.jsonl
```

This prints one JSON line per event (messages, threads, bots, rooms).

- `--kind K,...` filters by kind, for example `message,runtime`.
- `--screens` adds live frames.
- `--thread ID` can be repeated.
- `--job ID` follows every conversation of the job.
- `--until-settled` ends with the job's exit code.
- `--since CURSOR` starts after a given point.

A dropped connection resumes by itself. If it could not resume cleanly, the first line says `"resumed": false`. A refusal exits with 5. `--jsonl` is accepted and does nothing. Tool output longer than 1,000 characters arrives clipped, with `"clipped": true`.

## Set engine keys

```sh
zynai engine set claude --key-env ANTHROPIC_API_KEY --base-url https://gateway.example.com --install
zynai engine list
```

`KIND` is one of `claude`, `openai`, `openrouter`, `openai-compatible` (needs `--base-url`), `xai`, `groq`, `greenference`, `modelgo`, `mistral` and `cerebras`.

Give the key with `--key-env VAR` or `--key-file FILE`. It is written once, through the same setting Settings uses, and never printed or read back. An engine that already has a key is left alone unless you pass `--rotate`. A different `--base-url` on such an engine is not written either, and `--rotate` writes both. For `claude`, the key runs every Claude bot (engine `claude`). With `--only-claude-api` it runs only the "Claude (API key)" bots (engine `claudeApi`). `--install` installs the engine's command if it is missing and waits. `--dry-run` shows what would change. Changing keys needs a full-access session.

## The team file

A team file is YAML or JSON that describes teams and their briefs, bots (soul, model, approval, computer), skills, rooms and engines. `zynai team apply` makes the workspace match it.

```sh
zynai team apply launch-room.yaml
zynai team apply launch-room.yaml --check
zynai team export --team "Launch Room" --out exported.yaml
```

`apply` prints a plan, then makes the changes. Its options:

- `--dry-run` prints the plan only.
- `--check` also only plans, and exits 6 if anything would change.
- `--prune` allows deletes (see below).
- `--rotate-secrets` writes engine keys and secret base URLs again.
- `--wait-idle 2m` is how long to wait for a bot that is mid-turn.

An example of the closing lines:

```
team "Launch Room": create
bot "Room Lead": create
bot "Priya": create
Plan: 3 to create, 0 to change, 0 unchanged, 0 to delete.
Applied: 3 created, 0 changed, 0 deleted.
```

Running the same file again prints `No changes.`

`team export` writes `.yaml` or `.json`, with skills as `SKILL.md` files beside it. Engine keys become `{ env: SET_ME }` placeholders. Secrets inside souls, briefs and skills are replaced with `«redacted N chars»`, and `apply` leaves a field that carries that mark untouched.

How apply decides:

- Bots match by name (not case-sensitive), or by `was:` for a rename. A rename onto an existing name is refused.
- A field you leave out is left untouched.
- Teams and skills you do not list are never deleted.
- Bots and rooms that a team no longer lists are deleted only with `--prune`, and only in a team marked `prune: true`.
- Apply is not atomic. If it stops part way, it reports and exits 1, and applying again carries on.
- A bot in the middle of a turn is changed once it is idle, waiting up to `--wait-idle`.
- There are no extra confirmations. Where the server would ask (Auto on this computer, a Chief's access to other teams), the file that says so counts as the answer.

### Fields

The schema is in `server/headless/team-file.ts`. A secret is `{ env: NAME }` or `{ file: PATH }`. A key written straight into the file is refused.

```yaml
version: 1                      # required
engines:
  claude: { key: SECRET, baseUrl: URL-or-SECRET, everyClaudeBot: true, install: true }
  openai: { key: SECRET }       # also openrouter, xai, groq, greenference, modelgo, mistral, cerebras
  openaiCompatible: { key: SECRET, baseUrl: URL-or-SECRET }
defaults: { }                   # any bot field, applied to every bot
teams:
  - name: NAME                  # 1 to 60 characters
    brief: TEXT-or-{file: PATH}
    prune: true
bots:                           # at least one
  - name: NAME                  # 1 to 100 characters, unique
    was: OLD NAME
    team: TEAM
    title: TEXT
    description: TEXT
    chief: true                 # one per team; false removes it
    manages: [TEAM, ...]
    soul: TEXT-or-{file: PATH}  # up to 24,000 bytes
    model: INSTANCE/MODEL       # for example claude/claude-sonnet-5-5
    effort: none | low | medium | high | xhigh | max
    approval: ask | edits | auto | full
    computer: auto | off | browser | local | vm
    cwd: /full/path/on/the/server
    browser: true | false | { enabled: true, profile: guest }
    tools: { allow: [SELECTOR], deny: [SELECTOR] }
    skills: [{ file: PATH, enabled: true }]
rooms:
  - name: NAME
    team: TEAM
    members: [BOT NAME, ...]
    brief: TEXT
    responder: everyone | mentions | BOT NAME
```

Notes on the fields:

- `zynai models` lists the valid `INSTANCE/MODEL` values.
- A new bot starts at `full` approval. Custom approval can only be set in the app.
- `computer`: the schema in `team-file.ts` still accepts `cloud`, which belongs to a computer type that has been removed. Use only `auto`, `off`, `browser`, `local` and `vm`. (The shared type in `shared/bot-computers.ts` is now `auto`, `browser`, `local`, `off`, `vm` and `vps`, so the file's list needs fixing.)
- `tools` is described in [tool-selection.md](tool-selection.md). `{}` means every tool. `tools: {}` or `{deny: []}` clears an earlier selection.
- Paths are relative to the team file, and either path separator works. Souls, briefs and skills are read with LF line ends.

Apply refuses with exit 2, naming where, for: an unknown field, a duplicate name, two Chiefs in one team, `manages` without `chief`, a `model` that is not `INSTANCE/MODEL`, a `cwd` that is not a full path on the server (`/work/room`, or `C:\work\room` on Windows; `~` is refused), a missing file or environment variable, a key written inline, and values that are too long (a name or title that spans lines or exceeds 100 or 200 characters, a soul or team brief over 24,000 bytes, a room brief over 12,000 characters, a skill over 256 KiB).

It warns, but goes on, for a bot with no `computer`: Auto may ask which computer to use, and nobody is there to answer. An engine key and a secret base URL are read only when they must be written (no key yet, or `--rotate-secrets`).

Before it writes, the server checks (exit 1 on failure) that every model is offered by its engine, every room member exists or is made by the same file, and every `tools` selection is supported by that bot's engine. Claude, Codex and other agent engines can limit only MCP tools (`mcp:SERVER:TOOL`). A `native:` selector for them is refused. [tool-selection.md](tool-selection.md) says which engines can limit built-in tools.

### An example: Launch Room

```yaml
version: 1
engines:
  claude:
    key: { env: ANTHROPIC_API_KEY }        # or { file: /run/secrets/anthropic }
    baseUrl: { env: ANTHROPIC_BASE_URL }
    everyClaudeBot: true
    install: true
defaults:
  team: Launch Room
  model: claude/claude-haiku-5-5
  approval: full
  computer: browser
  browser: { enabled: true, profile: guest }
  cwd: /work/visitors
teams:
  - name: Launch Room
    prune: true
    brief: |
      We rehearse a product launch. Each visitor acts as a first-time visitor.
      Never sign up with real details, pay, post or email anyone. Never ask
      the person anything. Save a screenshot of each step as
      <your-name>-<step>.png, and end your report with a Markdown list of them.
bots:
  - name: Room Lead
    chief: true
    title: Runs the rehearsal
    description: Briefs the visitors and writes the report.
    model: claude/claude-sonnet-5-5
    effort: medium
    computer: local
    cwd: /work/room
    browser: false
    soul: { file: souls/room-lead.md }
    skills:
      - file: skills/launch-report/SKILL.md
  - name: Priya
    description: A skeptical procurement manager, 41, who buys software for 200 people.
  - name: Marcus
    description: A rushed founder, 29, on a 390x844 phone screen.
```

Then:

```sh
zynai run "Room Lead" "Rehearse the launch of https://example.com with every visitor, then write report.md." --timeout 45m --export ./rehearsal
```

Be careful here. The visitors read sites nobody has vetted. A Claude bot keeps its built-in tools (shell, file edits) whatever `tools` says. Run such bots in a throwaway sandbox, or give them an engine that can limit built-in tools.

## In CI

A GitHub Actions sketch (`.github/workflows/rehearse.yml`). It runs from a checkout, so it uses `pnpm zynai` for `zynai`:

```yaml
name: Rehearse
on: workflow_dispatch
jobs:
  rehearse:
    runs-on: ubuntu-latest
    env:
      URL: https://staging.example.com
    steps:
      - uses: actions/checkout@v4
      - run: npm install -g @anthropic-ai/claude-code
      - run: pnpm install
      - name: Start a server
        env:
          ZYNAI_ANTHROPIC_API_KEY: ${{ secrets.ANTHROPIC_API_KEY }}
        run: pnpm zynai serve --no-pair --data-dir "$RUNNER_TEMP/zynai" &
      - run: pnpm zynai doctor --wait 2m
      - run: pnpm zynai team apply team.yaml
      - run: pnpm zynai run "Release checker" "Check the deploy at ${{ env.URL }}" --timeout 20m --strict --export ./out
      - uses: actions/upload-artifact@v4
        if: always()
        with:
          name: rehearsal
          path: ./out
```

`doctor --wait 2m` waits for an engine too, so the key must be in the server's own environment. (A team file's `engines:` block, or `zynai engine set`, can set it later instead.)

The step fails on a failed job (exit 1), on someone being needed (3), or on a timeout (4).

To drive a workspace that is already running somewhere else, set `ZYNAI_URL` and pass a token from `zynai connect` as a secret file with `--token-file`.

The options of `zynai serve` (from `server/cli-usage.ts`) include `--port 8799`, `--data-dir DIR`, `--no-pair` (print no pairing code), `--local`, `--lan`, `--tailscale`, `--tunnel`, `--public-url` and `--domain`.

## For other agents

`zynai mcp` serves the same operations as MCP tools on standard input and output. See [mcp-server.md](mcp-server.md). Its tool `wait_for_conversation` waits on the same job and returns the same result as `wait`.

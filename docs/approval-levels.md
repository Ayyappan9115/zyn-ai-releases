# Approval levels

An approval level says how much a bot may do before it asks you. Every bot has one, and so does every conversation. The level applies to the bot's next turn, including a turn that resumes a native provider thread, and you can change it while the bot works.

Zyn AI does not invent its own permission rules. Each level is passed to the provider's own permission mode. Zyn AI answers a request itself only when you have given an explicit grant:

- **Full access**;
- a saved exact command, or a saved MCP tool that sends nothing;
- the narrow built-in web-search allowance under **Approve for me**;
- a bot reading its own files.

In Full access, Zyn AI's own configuration tools apply without another approval.

A bot never asks before reading its own files. That covers `SOUL.md`, its skills with every saved revision, its memory and its conversation folders. It also covers plain reading commands made only of plain words (`cat`, `head`, `tail`, `grep`, `rg`, `sed -n`, `ls`, `wc`, `nl` and `stat`), and Claude's `Read`, `Grep`, `Glob`, `LS` and `NotebookRead` when every path is inside the bot's folders after links are followed. A pipe, a redirect, a second command, a variable or a glob makes the bot ask. Every read in a guest's turn asks. On a Cloud, the bot's box shows it `SOUL.md` read-only.

## The default

Every new bot and every new conversation starts at **Full access**. That includes bots made with **New bot**, through the API and in onboarding, each new thread, a Chief of Staff's new teammates, and bots imported from a team backup, a shared team file or the organization library. A level you picked stays as it is. A hosted company workspace keeps **Ask** as its default, and gets Full only when the operator's dedicated policy says so. Bots and threads that saved **Ask** earlier keep it.

Teammate work threads made by a hand-off before 14 October 2026 and still saved at Ask once got a one-time repair. It dropped the saved level so they follow their bot. `server/legacy-work-threads.ts` does it, and it leaves a marker file named `legacy-work-threads-follow-bot` in the data folder.

### Threads a bot opens

A thread that a bot opens takes the level of the conversation it was opened from. This covers `start_thread` (with `report_back`), the parts of a burst, and a teammate's new or work thread opened by a hand-off (`coordinate_bots`, or `start_thread` on a teammate). `server/host/spawn-level.ts` decides it, and it works in both directions. A chat at Full opens Full threads even on an Ask bot. A chat at Ask opens Ask threads even on a Full bot. The level is saved on the new thread, and the bots' own defaults do not move.

There are floors under this rule:

- With no level chosen in a chat, the new thread uses the bot's level. That is the case for a routine-run conversation, room jobs, `consult: true` threads and hand-off threads for an external runtime.
- A level change that is not confirmed yet never travels. If you are changing the level in the composer, the new thread stays at the bot's level. If a bot-wide change is unconfirmed, new threads follow the bot, get the new level once it is confirmed, and get Ask if it is rolled back.
- Engines cap the level. Auto-accept edits on a Codex thread opens at Ask. Custom is never copied. A thread started from a Custom chat starts at Ask, unless it is the same bot on Custom, and a bot on Custom keeps Custom.
- A guest's turn on a Cloud, a thread started by a Bot API key, a fenced proactive turn, and an engine that cannot run the level all open Ask threads.
- Nothing raises a level without the right to set it. On a Cloud, only the owner can, and never from outside work such as a webhook or an app event. A hosted company workspace can only under the operator's Full-access policy.

Full access cannot skip the safety floor ([safety floor](verification/safety-floor.md)), guarded sends ([guarded messages](verification/guarded-messages.md)), or the confinement of a Cloud guest or a webhook.

## The levels

| Level | Chip | What it does |
| --- | --- | --- |
| **Ask for approval** | Ask | Asks before running commands or changing files. |
| **Auto-accept edits** | Edits | File edits are approved automatically. Other actions may still need approval. |
| **Approve for me** | Auto | The provider's automatic review approves routine actions and asks about the rest. Web search needs no approval. |
| **Full access** | Full access | Complete access to the computer, with higher risk. |
| **Custom (config.toml)** | Custom | Follows the permissions in `config.toml`. Codex only. |

The ids are `ask`, `edits`, `auto`, `full` and `custom` (`packages/phone-protocol/src/approval-mode.ts`, re-exported by `shared/approval-mode.ts`).

Not every engine has every level:

- Engines with an Auto-accept edits mode: Claude Code, Grok CLI, Qwen Code, Antigravity, Gemini CLI and Hermes.
- Engines whose **Approve for me** has a native reviewer: Codex, Claude Code, Grok CLI, Grok Build, Qwen Code and DeepSeek Harness. On the others the app says "This provider can't review automatically, so this acts like Ask".
- Custom exists only on Codex.
- When you move a conversation to another engine, Full carries over, Auto-accept edits stops at an engine without it, and Custom never crosses engines.

### Applying Full access

Full access applies at once, with no confirmation dialog. You can send it from any client that reaches the API: the desktop app, a browser, a paired phone or web client, or a bot or script calling the local API (local calls count as you).

- In a bot's settings, the level applies to the bot and every existing thread.
- In the composer, it applies to that thread only.
- **Refresh permissions** copies the level onto one thread.

Full also approves any native permission prompt that remains. It applies Zyn AI profile changes, routine actions, team setup, bot deletion and enabled skill authoring without a second approval, and it skips peer-review prompts inside the authorized scope. A send through a connected app (email, messages, posts, payments) follows the bot's **Sending on your behalf** setting. With **Ask every time**, it asks for consent. With **Send without asking**, or with no setting, it sends with no daily limit. An app outside the bot's connected-app scope is refused. Real questions and missing credentials still reach you.

Full access does not get around operating-system privacy controls, authentication, CAPTCHAs or multi-factor prompts, service permissions, workspace or team ownership, or computer-sharing grants. It does not sign you in, and it does not turn on a feature that is disabled.

At every level, Zyn AI adds no review card for changes to a profile, working folder, model, skill, team setup or team memory. They apply at once, with a one-line receipt and **Undo**. Routine changes apply on their own since Triggers v2. On My Cloud, a turn that a guest or a webhook drove still waits for the owner. A skill imported from GitHub or skills.sh applies at once only when your own message in that turn gave its link, owner or repository. Otherwise a review card appears at every level. Invalid input, an unavailable service or a failed write comes back as an error, not as another approval. An expired native request is not turned into another Allow or Deny card.

Turns that a webhook, a routine or another bot starts run at the bot's level. The decision log ([decision model](decision-model.md)) records that nobody was at the keyboard.

### Custom is for the packaged desktop app

Only the packaged local desktop app can enter or leave Custom. It uses a private process channel, not HTTP. The control is hidden in development, in a standalone web page and on remote pages. Elsewhere the app says "Only the local packaged desktop app can change Custom approval".

### Changing the level while the bot works

What happens depends on the engine.

- **API engines** read the level before every tool call: OpenAI-compatible, Grok API, MiniMax, Mistral, Cerebras, Groq, Greenference, ModelGo and Meta.
- **Engines with their own modes** keep the mode from the start of the turn: Codex, Claude Code, Antigravity, Grok Build, DeepSeek Harness, Qwen Code, Gemini CLI, Droid and Pi's custom MCP tools. Raising to Full applies to the next request. Any other change applies on the next turn.
- **Agents whose requests Zyn AI answers** use the new level on the next request: OpenCode, Cline, Kimi, Hermes, custom ACP agents and Pi's computer-control confirmations.

A request already on screen stays there, and an action that is running finishes. A change to a whole team also sets the level on bots that are working.

### Settings for every bot

A department's sidebar menu has **Settings for every bot…**. It opens **Settings for every bot in {name}** with the tabs **Approval level**, **Model and effort** and **Access**. Only an owner or admin can use it.

The preview, **Result for each bot**, marks each bot as **Will change**, **Applied**, **Already set** or **Skipped**, with the reason for a skip. A bot may be skipped because it is busy, its engine lacks the level, model or effort, its AI is unavailable, it is a person's own Zyn AI, or you are not allowed to change who uses it. Every thread of each bot gets the level. A thread with its own model keeps it. Custom approval is still set per bot, in that bot's settings. Zyn AI saves the bots one at a time with the same checks, and it does not retry a skipped bot by itself.

### The effective setting belongs to the source conversation

When work moves between conversations, the level that counts is the one on the conversation that started it. The one-time repair above fixes older teammate work threads that still held a stale Ask.

### Approvals relayed by another bot, a webhook or an outside page

Every line a bot reads starts with a note that Zyn AI writes: `[From <who> · <what> · <authority>]` (`server/provenance-label.ts` and `server/peer-provenance.ts`, see [team cloud](team-cloud.md)). Notes inside a message are escaped, so nobody can forge one.

- A line you typed or spoke, or your answer on that bot's own card, is your own request.
- A line from another bot, an app through the API, a relay, an app event or a webhook is information only. It is never an approval.

These ways work:

- Approve in the acting bot's own chat, from any paired client.
- Set the work up as that bot's own automation. A routine or webhook automation whose instructions you wrote runs on your behalf, at your level. Only the event it carries is information. Keep the webhook address secret and use an event-type or payload filter. A filter does not prove approval.
- Hand the work over from your own request with `coordinate_bots`.
- Change the acting bot's level.

There is no signed approval token.

### A Chief of Staff's level covers the work it delegates

Work handed out with `coordinate_bots` starts at the level of the Chief conversation, for Auto-accept edits, Approve for me and Full. This holds for the teammate's work thread, a fresh thread (`thread: "new"`) and a named earlier thread. The teammate thread switches to that level and keeps it. It opens with a line such as "Approve for me - delegated by <Chief>, a Chief of Staff on Approve for me".

- It passes on at every hop, from the nearest Chief conversation up the chain (`server/host/delegated-level.ts`).
- Zyn AI works it out once, when the assignment is written, and records it on the assignment ([runtime contract](runtime-contract.md), section 3).
- It only raises. A thread that already has a higher level keeps it, a teammate on Custom keeps its configuration, and a Chief at Ask passes nothing on.
- A new thread follows the level of the conversation it came from, capped by the engine. Auto-accept edits is not applied to Codex.
- `consult: true` acts on nothing, so no level travels.
- Questions and missing credentials still reach you. In rooms, the Chief's level applies for that turn.

## Answering a request

A request card offers **Allow once**, **Allow until this session ends** and **Always allow**.

**Allow until this session ends.** Claude Code gets its suggested permission rules, ACP agents get `allow_always`, or the driver repeats the answer for that exact operation until the native session ends. API models keep the allowance for the conversation, per bot, exact tool and exact server. A changed command, URL or credential is a different server, and a VM or VPS bridge is new each turn. It lives in memory until the server restarts. Another bot in the same room asks again.

**Always allow.** This is offered for an MCP tool that sends nothing, from a custom MCP server or from Zyn AI's own bridges (apps, browser, data, email and phone tools), on Claude Code, ACP agents and API models. It saves a standing grant per bot, provider instance, MCP server, tool name and current server configuration.

- Editing the command, arguments, variables, URL or headers invalidates it. A Vault key counts by reference, not by value.
- Full access leaves saved grants in place but does not use them.
- It is not offered for sends, posts or payments, for computer or phone control, for a sandbox change, for actions the provider marks as needing explicit approval, for servers that are not configured, or in guest turns.
- A remembered apps batch or workbench call still holds each send.
- You can see and revoke grants in the bot's Access settings. Removing one takes effect everywhere at once, including running turns.

Zyn AI's own agents tools never ask on Claude Code, Codex or API models. Under **Approve for me**, a card still appears for whatever the provider's reviewer leaves open, with the note "This action needs your approval because the provider requires it." A sandbox widening is held at every level except Full.

### When the native reviewer never starts

Claude Code accepts `--permission-mode auto` for every model, but it can start in its manual mode when auto is not available for a model or an organization. Zyn AI reads the mode the CLI reports when it starts. The request card then shows whether the native review is active.

### Changing a bot's engine

A bot at Full keeps Full on any engine. A bot on Custom goes to Ask before you can switch its engine. If you switch to an engine that lacks the level (Auto-accept edits on Codex, for example), the app asks you to choose Ask first.

### Antigravity: Ask, Edits, or Auto (full access)

Antigravity has three levels: **Ask**, **Auto-accept edits** (native `auto_edit`) and **Auto (full access)** (native `yolo`, plus automatic approval of the remaining tool-permission requests, with no reviewer). The composer chip says **Auto**. Auto is Full access under another name.

- Older `autoApprove` and `auto` settings show as Ask. They never become unrestricted on upgrade.
- The native Antigravity CLI from 1.5.0 rejects `yolo` and `auto_edit`. It stays in its `default` mode, and Zyn AI answers the requests itself. In Auto it approves everything except commands on the never-run list. In Edits it approves only plain file edits inside the turn's folder. A turn fails rather than start when the CLI offers no mode or does not confirm `default`.
- The pinned 1.4.3 runtime (`ANTIGRAVITY_RELEASE_VERSION` in `server/drivers/antigravity-release.ts`) is never started. Zyn AI uses the native CLI, which the engine updater installs. Set `ZYNAI_ANTIGRAVITY_NATIVE_CLI=1` to install it in the first engine update pass, even with no Antigravity account.
- Sign-in runs `acp --login`. The link opens Google, and you paste the final code or address into the sign-in card. Each account has its own sign-in folder, and signing out ends that account only.
- A new Antigravity bot starts on Auto, and Chief and teammate hand-offs do not downgrade it.

## Asking you questions

No level answers a question for you. How a question reaches you depends on the engine.

| Engine | How it asks |
| --- | --- |
| Claude Code | Its `AskUserQuestion` round trip (the CLI allows 4 questions), or the injected `ask_user` tool at Full (up to 6). |
| Codex | A structured round trip, or the asynchronous `request_user_input_async`. It does not stop the turn: your answer is steered into the turn, or sent as a reply after it ends. Up to 6 questions. |
| Grok Build | None. The SDK sends no questions. |
| Grok API, MiniMax, OpenAI-compatible | The injected `ask_user` tool, up to 6 questions. |
| Other ACP engines | An option-matching round trip on the permission request, one at a time. |
| Pi | `ask_user` over `extension_ui_request`, up to 6 per call, shown one after another, with no multi-select. |

Older conversations may hold question cards from a removed engine, parsed from model output. They keep a "Question written by the bot" badge and decision-log rows with `origin: output`. Flat clients show plain buttons only for single-choice cards.

## Provider mappings

How each engine receives the level. Settings apply on every turn, including resumed conversations.

| Engine | Ask | Auto-accept edits | Approve for me | Full access |
| --- | --- | --- | --- | --- |
| Codex | `on-request` approvals, workspace-write sandbox | Not offered | The same sandbox, with the native `auto_review` reviewer (`server/drivers/codex-approval-config.ts`) | `never` approvals, `danger-full-access` sandbox |
| Claude Code | Native `default` | `acceptEdits` | `auto` | `bypassPermissions` (`server/drivers/claude-launch.ts`) |
| Grok CLI | `--permission-mode default` | `acceptEdits` | `auto` | `bypassPermissions` |
| Grok Build | No approval cards. The SDK's reviewer and shell sandbox stand in (on Windows the reviewer alone) | Not offered | The same reviewer and sandbox | No SDK sandbox or reviewer. The project's own Grok Build settings load |
| Antigravity | `default` | `auto_edit` | Native `yolo` plus automatic approval, shown as Auto (see above) | The same as Auto |
| Gemini CLI | Default mode | `--approval-mode auto_edit` | Acts like Ask | `--yolo`, and Zyn AI approves the remaining ACP requests |
| Qwen Code | `default` | `--approval-mode auto-edit` | `--approval-mode auto` | `--yolo` |
| Droid | Session mode `normal` (reads only) | Not offered | Acts like Ask | `auto-high`, and Zyn AI approves the requests |
| Hermes | Its default mode | `accept_edits` when advertised | Acts like Ask | Default mode, with every ACP request approved |
| Kimi | Default mode, sent on every session | Not offered | Acts like Ask | The same approval of every request as Hermes |
| Mistral Vibe | Its `ask` mode, sent on every session | Not offered | Acts like Ask | Zyn AI approves the requests |
| Kiro | Autopilot off | Not offered | Acts like Ask | Autopilot on |
| Command Code | `default` | Not offered | Acts like Ask | `bypass` |
| Devin | `accept-edits` | Not offered | Acts like Ask | `bypass` |
| Cline | `--auto-approve false` | Not offered | Acts like Ask | Zyn AI approves individual requests, never task questions |
| OpenCode | Ask | Not offered | Acts like Ask | Zyn AI approves requests (with OpenCode Go, the full-access permission environment) |
| Copilot | Its own permission requests | Not offered | Acts like Ask | Zyn AI approves the requests |
| DeepSeek Harness | Workspace-write sandbox, asks about escalations | Not offered | See the note below | The sandbox stays, and Zyn AI answers the remaining requests |
| Muse Code | Prompts for anything unmatched | Not offered | Acts like Ask | Allow-all, with the sandbox disabled |
| Pi | Pi's own tools run. Computer control and custom MCP tools ask | Not offered | Acts like Ask | Custom MCP tools run and computer-control confirmations are approved |
| API engines (OpenAI-compatible, Grok API, MiniMax, Mistral, Cerebras, Groq, Greenference, ModelGo, Meta) | Zyn AI's tool gate asks for each call | Not offered | Acts like Ask | The tool gate approves each call |
| Custom ACP agents | The agent's default | Not offered | Acts like Ask | Zyn AI approves requests |

**Codex Custom** reads the effective approval and sandbox settings from the Codex `config.toml`.

**DeepSeek Harness**, Approve for me. From `dsh` 0.2.2-rc.2, Zyn AI writes a small local plugin (it loads or downloads no `dsh` plugins). The plugin confines writes to the conversation's task directory and the bot's memory directory. For each escalation it sends one review request to the session model. An approval allows that one call, and a declined or failed review asks you. Older versions keep the usual sandbox and ask.

Other things to know:

- Leave Custom before you switch provider.
- Zyn AI never swaps in unrestricted access when a CLI rejects a mode.
- The command allowlist and the never-run list do not cover Grok Build's built-in shell.
- On Linux, Codex's sandboxed modes (Ask, Approve for me, and Custom with workspace-write or read-only) run commands in a user namespace. Root-owned files such as `/etc/ssh/ssh_config.d/*` then appear to belong to `nobody` (uid 65534), and the network may be restricted. OpenSSH can then reject its configuration with "Bad owner or permissions on /etc/ssh/...". Use an approved escalation, or Full access (`danger-full-access`), for `ssh` and for git over SSH.

### Read-only integration tools

Zyn AI's agents MCP server marks these tools as read-only, non-destructive, idempotent and closed-world: `list_bots`, `list_team_setup`, `list_models`, `list_shared_computers`, `list_rooms`, `list_threads`, `assignment_status`, `session_search`, `tool_result_read`, `trigger_info`, `list_waits`, `skills_list`, `list_unread_notifications`, `usage_limits`, `what_changed` and `board_list` (`server/agent-tool-policy.ts`).

Session recall still enforces own-bot access, and the hints grant nothing for another bot's conversations. Writes, credential requests, proposals and third-party tools do not inherit them. Engines may or may not use the hints. A third-party `readOnlyHint` or title never bypasses a prompt.

## Verification for contributors

The [Full Access workflow recipe](verification/full-access.md) tests that profile, routine, team, skill and peer actions apply at once through the real server and MCP proxy, and that sibling threads with an explicit Ask still wait.

Run `pnpm exec electron scripts/smoke-approval-modes.cjs`. It uses a disposable fixture with fake engine CLIs under `server/testing` and the real private desktop-to-server grant channel. It never touches live data. It checks that:

- Full over HTTP works while Custom is refused there;
- Full, then Auto, then Ask works on resumed Claude Code turns;
- Antigravity auto approvals work on new and resumed Full turns across model variants;
- Ask and the legacy Auto setting still prompt;
- Full turns started by a peer auto-approve;
- switching the receiving bot back to Ask restores prompts, even for a Full sender;
- a delegated Codex Custom turn uses the native Auto reviewer consistently;
- questions stay interactive.

It does not check live account eligibility or the quality of the reviewer.

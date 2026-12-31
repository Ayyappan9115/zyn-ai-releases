# Tool selection

A bot's model is offered a catalog of tools. Small local models struggle with a long catalog, and some bots simply should not have every tool. Tool selection lets the bot's owner narrow what the model is offered.

Open the bot's settings, go to **Access** and find the **Tool selection** card. It says "Advanced: limit which tools this bot is offered. Approvals you already gave still apply." Under "Tools on offer" you choose one of two modes:

- **Every current tool** keeps the defaults of the engine and its integrations.
- **Custom selection** lets you write lists of tools.

With a custom selection, you have three ways to work:

- Leave **Restrict to the listed tools** checked. Only the tools in the Allow list are offered. Zyn AI turns this on for you the first time you choose Custom. An empty Allow list means no tools at all. The card reminds you: "With an empty Allow list, no tools are selected. Save to apply it." and its status reads "No tools chosen".
- Uncheck it to keep the current catalog and remove only what the Exclude list names.
- In both cases Exclude wins over Allow.

The two text boxes are "Allow (one per line)" and "Exclude (one per line)". Choose **Save tool selection**. When it works, the status reads "Custom selection saved". The card links to this page as **Examples and supported AIs**.

This card is separate from the **Tools** card, which has switches for groups such as Data, Pages and apps, Images and Email.

When you save:

- You can save while the bot is working. Tools you added show up from its next turn. Tools you removed may disappear sooner. To take access away from tools the bot has already loaded, stop its turns.
- A save that fails never grants tools you newly switched on. Removals may stay active in the running app even when saving fails, so retry to keep them after a restart.
- Duplicating a bot copies its selection as it was at that moment.
- A bot can propose changes to its own profile, but those proposals cannot edit this owner setting.
- If a saved selection is damaged, the card says "This bot can't start because its saved tool selection is damaged. Pick its tools again to repair it."

After a turn, the card can also report how the catalog went: "On its last turn, {listed} of the {limit} tools its AI can take at once were listed." and "Tool search found these instead: {names}".

## Names and examples

Each line names a tool by its original name, the one it has before any model alias:

- `native:<name>` for a tool of the engine itself,
- `mcp:<server>:<name>` for a tool from an MCP server.

A name of `*` stands for everything in the group, as in `native:*` or `mcp:mail:*`. A partial wildcard such as `native:read*` is invalid. Names are case-sensitive. A server name matches `^[a-z][a-z\d_-]{0,31}$`. Each list holds up to 256 selectors, each up to 1,024 characters, with no control characters.

Two rules decide edge cases. A malformed saved selection allows nothing. A valid name that is not available selects nothing: it never falls back to "everything". Zyn AI stores the choice on the bot as `toolScope: { allow?: string[], deny?: string[] }`, and no `toolScope` means every tool. A headless team file spells it `tools: { allow: [SELECTOR], deny: [SELECTOR] }` (see [the headless CLI](headless-cli.md)).

A Pi bot that only drafts text:

```
Allow:
native:read
native:edit
native:write
```

with **Restrict to the listed tools** checked.

A Pi bot that may use one tool from a custom MCP server:

```
Allow:
mcp:mail:read_notes
```

A selector does not switch a server on. The `mail` server must also be selected in the bot's existing MCP servers card, and a selector does not connect an account or grant integration access. Pi sends the selected MCP tool schemas straight to the model.

The examples under the text boxes change with the engine. Grok shows `native:read_file`, `native:search_replace` and `native:write`. Engines that take only MCP tools show `native:*` and `mcp:mail:read_notes`.

### Zyn AI's own tools

Zyn AI's own tools live on an MCP server named `agents`, so you select them as `mcp:agents:<tool>`. A few of them bundle several jobs. The name you select is the tool the model sees, and the jobs inside it have their own names:

| Tool | Names inside it |
| --- | --- |
| `trigger_info` | `list_triggers`, and `list_trigger_events` (`action: "events"`) |
| `trigger` | `create_trigger` (`action: "create"`), and `manage_trigger` for every other action |
| `delete_trigger` | `manage_trigger`, for its delete |
| `manage_room` | `create_room` (`action: "create"`), and `manage_room` for every other action |
| `session_search` | `session_read` (with `thread_id` or `message_id`), and `session_search` |
| `show_widget` | `update_widget` (with `widget_id`), and `show_widget` |
| `show_html` | `update_html` (with `app_id`), and `show_html` |
| `x_search` | `x_user_posts`, `x_post` and `x_profile` (by `action`), and `x_search` |

A tool is offered when the selection allows any of the jobs inside it, and every call is checked against the job it really does. Some examples:

- `mcp:agents:trigger` in Exclude removes every change to a trigger except deleting. Deleting is removed by `mcp:agents:delete_trigger`.
- `mcp:agents:create_trigger` in Exclude only stops creating.
- `mcp:agents:manage_trigger` in Exclude stops every other change, deleting included.

Deleting a trigger is its own tool on purpose: saying "always allow" for a tool by name can then never widen into a delete.

## Engine support

Not every engine can honour a selection. The list below comes from `shared/tool-scope-support.ts`.

| Support | Engines (driver kinds) |
| --- | --- |
| Native and app-supplied MCP tools | `grok`, `grokAgent` (Grok API), `piAgent` (Pi), `openai-compat`, `mistral`, `minimax`, `cerebras`, `groq`, `greenference`, `modelgo`, `meta` |
| App-supplied MCP tools only | `grokBuild`, `claudeAgent` (Claude), `codex`, `geminiAgent` (Gemini), `kimiAgent` (Kimi), `droidAgent` (Droid), `opencodeGo` (OpenCode), `qwenAgent` (Qwen), `hermesAgent` (Hermes), `clineAgent` (Cline), `copilotAgent` (GitHub Copilot), `commandCodeAgent` (Command Code), `kiroAgent` (Kiro), `devinAgent` (Devin), `ompAgent` (OMP), `mistralVibeAgent` (Mistral (Vibe)), `deepseekAgent` (DeepSeek Harness), `customAcp` (Custom (ACP)), `antigravityAgent` (Antigravity), `museCode` |
| No selection | `ag-ui` (external AG-UI agents) |

For an engine in the second row, keep `native:*` in Allow and do not exclude native tools. Only MCP tools can be narrowed there.

If an engine cannot honour a selection, the turn stops before any prompt is sent, with a setup error:

- "This AI doesn't support tool selection. With this selection, the turn stops before a prompt is sent. Pick an AI that supports it."
- "This AI can't restrict native tools. Leave native:* in Allow with no native exclusions, or pick an AI that supports it. With this selection, the turn stops before a prompt is sent."

The engine layer reports the same problems as "{engine}: tool selection is not supported by this engine. Choose a supported engine." and "{engine}: native tool selection is not supported by this engine. Keep native:* in the selection or choose a supported engine."

Notes for particular engines:

- Grok through its CLI: the card says "Native selection in Grok CLI needs version 1.0.41. For MCP tools, also allow native:search_tool and native:use_tool, or switch to Pi."
- Grok Build selects at the MCP level only. A scoped Grok Build turn loads none of the person's or project's own Grok Build settings, so only the selected servers are there.
- A scoped Claude turn needs a modern CLI with strict MCP isolation. It cannot inherit the CLI's own MCP configuration.
- A scoped Codex turn checks its effective MCP configuration before it starts the prompt. Each Codex MCP mount keeps its own private gate settings on new and resumed threads, and custom servers keep their approval prompts.
- Native selection for the other CLI engines needs provider contracts that Zyn AI has not verified yet. The settings warning is deliberate: it does not claim an engine can enforce a restriction its contract does not support.

## Approvals and access

A selection only narrows what is available. It does not replace any other control:

- Approval modes, guest restrictions, integration permissions and host-control confirmation all still apply.
- Auto and Full approval never bring back a tool you excluded.
- Zyn AI filters both MCP discovery and MCP calls, including servers reached by URL and results with a zero budget.
- It is not a sandbox for commands, files or credentials. If you allow a shell tool, that tool keeps all its authority.
- A bot with a tool selection is never bridged to another agent (see [the agents tool bridge](agents-tool-bridge.md)).

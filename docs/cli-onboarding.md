# Terminal setup

The terminal command is not published to npm yet, so `npm install -g zynai` and `npx zynai` do not work. Install [Node.js](https://nodejs.org/) 24 or newer and [pnpm](https://pnpm.io/), then run it from a checkout of this repository:

```sh
pnpm install
pnpm zynai
```

Everywhere below, `zynai` means `pnpm zynai` (for example `pnpm zynai setup`). The built desktop app and the Docker and Podman installers in [self-hosting](self-hosting.md) need no Node.

Use the same command next time. The first launch guides you through setup; later launches reuse your saved AI connection and phone-access choice. `zynai start` is the same as the bare command. If that workspace is already running, Zyn AI opens it instead of starting a second server.

## First launch

Setup is a Clack wizard. Choose with `↑`/`↓` and `Enter`; in a basic terminal the options are numbered.

1. **Provider.** Pick `ChatGPT/Codex`, `Claude Code` or an API service. Supported connections you have already configured are listed too.
2. **Sign-in.** Log in with the provider, or type an API key into a masked prompt. If the Codex or Claude command-line tool is missing, Zyn AI asks before installing it. Codex also offers device-code login for remote shells. For API access you can choose `OpenAI`, `OpenRouter`, `Groq`, or any other OpenAI-compatible endpoint.
3. **Model and save.** With an API key, Zyn AI asks consent to send a tiny probe message, which might be billed. A native CLI connection only checks your login and never probes the model; whether you have access shows up at the first send.
4. **Phone.** Optional: pick `Skip for now` to bypass it. Your AI settings are already stored by then.

Next the workspace starts and a tab opens on this computer at the local address. Over SSH, or on a machine with no desktop, you have to reach the printed address yourself by some other route, because automatic launching targets only the local address. `--no-open` suppresses it.

Keep that terminal open: the process runs inside it and is not a system service. Press `Ctrl-C` to end it; your data stays intact, and closing a browser tab does not stop it. Bots run only while your computer and the server are both up.

Agent tooling comes from Codex and Claude Code. For the time being, API keys give you chat alone. Chat subscriptions leave out metered API use. If you alter the stored default, **new bots only** pick it up; bots and chats that exist keep theirs.

## Optional phone access

Your phone cannot reach this computer's `localhost`, and the launcher does not bind the LAN address either. A phone QR code shows up only after a configured HTTPS address has passed a check against this workspace.

Pick one connection method:

- **Managed HTTPS address (not available yet):** this needs the Zyn AI hosted tunnel and accounts service, which is not running, so prefer Tailscale or your own HTTPS address below. Where it is offered, setup asks explicit permission for a public endpoint through Cloudflare and a possible connector download. Device pairing protects chat and settings; the pairing page and basic server identity remain publicly reachable. Sign in to an **Zyn AI account** using an emailed code, or reuse this machine's saved account. This account is separate from ChatGPT, Claude, or an API-provider account. The connection stays active while Zyn AI runs.
- **Existing Tailscale:** your computer and phone are logged in to one tailnet that has HTTPS certificates switched on. Setup asks for your approval before it turns on HTTPS serving there. Installing Tailscale and logging in stay your job.
- **Existing HTTPS address (advanced):** supply the origin of a reverse proxy you already configured, such as `https://zynai.example.com`. Do not paste a password, path, query, or pairing code. Entering an address does not create the proxy or open a LAN listener.

When the link is ready, do this on your phone:

- **iPhone/iPad:** point the Camera at the QR code, which launches Safari. With the Zyn AI iOS app installed, scan in the app instead, or paste the whole link into it.
- **Android:** the QR code encodes an app link, so scan it from inside the Zyn AI app. To go through a browser, open the web URL shown above the QR code and enter the code by hand.

Then tap **Connect** on the phone, because scanning alone does not pair it. The code is private and single-use, and it expires after `10 minutes`. The guided flow grants a client permission that covers chat and approvals, while settings and pairing admin stay out.

If the workspace starts but its HTTPS check fails, the local workspace remains usable and no phone code is created. Fix the connection and run `zynai pair` in another terminal to try again. A missing account, connector, or Tailscale prerequisite can prevent startup; follow the printed error, or use `zynai --local`. To add phone access after skipping it, stop the server, run `zynai setup`, then start it again.

## Commands

The commands below are written as `zynai`, which means `pnpm zynai` run from a checkout. There is no global install and no `npx` use, because the package is not published.

| Command | Use |
| --- | --- |
| `zynai` | Set up once, then start with saved settings. |
| `zynai setup` | Revisit AI and optional phone setup, save, and exit without starting. This is not a reset. |
| `zynai --no-open` | Start without opening a browser. |
| `zynai --local` | Ignore saved remote access for this launch; keep the saved choice for next time. |
| `zynai --no-pair` | Suppress phone setup prompts and pairing invitations. This does **not** turn off saved remote access; use `--local` for that. |
| `zynai pair` | Create another phone invitation while the configured workspace and HTTPS connection are running. |
| `zynai devices` | List paired devices; `zynai devices revoke ID` signs one out. |
| `zynai serve` | Start without onboarding prompts or automatic browser opening; specify remote-access flags explicitly for a service. |
| `zynai account login` | Sign in to a Zyn AI account for `--tunnel` (hosted service, not available yet); this does not sign in to an AI provider or start the tunnel. |

`start` takes every server option that `serve` does (for example `--port`, `--data-dir`, `--tailscale`, `--tunnel` and `--public-url`). If you use a non-default data directory or port, repeat it on every start and every pairing run:

```sh
zynai setup --data-dir /path/to/zynai-data --port 8799
zynai --data-dir /path/to/zynai-data --port 8799
```

An interactive terminal is required for setup. Once setup is done, you can run non-interactively. Stop the server before editing its setup or access mode: an instance that is already up keeps hold of any remote link, and `--local` cannot release it. None of this requires removing configuration, bots or conversations.

## Credentials and cancellation

As you type a key, it is masked. When you add an API connection, its key goes into `config.json` in the data directory, stored as plain text (not encrypted) and with mode `0600` on Unix. For managed access, the account's credentials are kept in `tunnel-account.json`; that is plain text too, `0600` on Unix. Keep both files and their backups private. Logins to native providers are handled by that provider's own CLI.

The packaged desktop app keeps provider and service keys out of `config.json`. Instead the operating system seals them into `credentials.bin`: `Keychain` on macOS, `DPAPI` on Windows, and the system secret store on Linux (a Linux desktop with no such store gets only Electron's fixed-key obfuscation). Keys already found in `config.json` move into it at startup. Plaintext also remains in `config.json` on the desktop: MCP header values, per-engine keys (`environment` or `key`), `OpenCode` provider keys and any key typed into this CLI setup. `mcp-oauth.json` is plaintext too.

Ctrl-C during AI setup leaves unsaved Zyn AI changes unapplied. Installations and provider sign-ins already completed remain available. Ctrl-C during the later phone step keeps the AI setup you already saved, exits without starting a server, and does not undo an account sign-in already completed. Run `zynai setup` to continue; no destructive reset is needed.

See [self-hosting](self-hosting.md) for remote access, and [the VPS guide](deploy-vps.md) for ways to run it in the background.

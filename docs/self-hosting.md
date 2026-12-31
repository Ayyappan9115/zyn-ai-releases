# Self-hosting the Zyn AI server

Prefer to keep the app and its agents on the machine you use today, with a VPS that serves only as a
bot’s remote desktop, see [Bring Your Own VPS](byo-vps.md).

Host the server on hardware you control: a rented VPS, a spare box at home, a
Mac mini on a shelf. Once it runs, the desktop app, browsers and phones all
attach to it. Whichever route you pick, the finish is identical: the server
prints **one link**, ready to paste into Zyn AI through
**`＋ → Connect to another computer`**.

> **Security first:** the server listens on `127.0.0.1:8799` only, and any
> program on that machine is trusted as its owner. Do not publish that port as
> it is. Let one
> of the ways in below reach it: `--public-url`, `--domain`,
> `--tailscale` or `--lan` (`--tunnel` needs the hosted service, which is not
> available yet). Every device that comes in through one of them has
> to pair before it can do anything.
> Where several people share one server, also read [Loopback trust](#loopback-trust-owner-or-service).

Every switch is explained on the [Feature switches](feature-flags.md) page, along with its default and the config-file steps.

## From the desktop app, with no terminal

> **Setting up a new server this way does not work yet**, because the `zynai`
> npm package it installs is not published.

The desktop app can install the server on a machine it reaches over SSH with no
password prompt, which means a key sits in your SSH agent or in
`~/.ssh/config`. Click through
`Settings → Devices → Add a device → Your own server`.

1. **Pick the machine.** The list offers the `Host` names from
   `~/.ssh/config`, leaving out git hosts such as github.com. You can also type
   `user@address`. A display name can be added if you like.
2. **The app checks it** first, over SSH, before anything is touched. The machine must run
   Linux or macOS on 64-bit ARM or Intel/AMD, use `glibc` (so not Alpine), have
   1 GB free, and offer `curl` or `wget`, `tar`, `gzip` and a SHA-256 tool. On
   Linux it also needs a systemd user session. All checks must pass before
   anything changes, and when a machine cannot be used the app states the reason.
3. **The install needs no root, no Docker and no domain.** It keeps its files all under
   `~/.zynai-server` on that machine: Node.js 24 from nodejs.org (checked
   against its pinned SHA-256), the `zynai` npm package at this app's
   version, in `app/<version>`, with your data in `data/`. The server listens
   on `127.0.0.1:8799` there, or takes the next free pair of ports when 8799 is
   busy.
4. **It keeps the server running as your user, not root,** through a systemd *user* unit
   (`~/.config/systemd/user/zynai-server.service`) on Linux, a
   LaunchAgent (`~/Library/LaunchAgents/com.zynai.server.plist`) on
macOS. On Linux the app also tries `loginctl enable-linger`. If the
distribution insists on an administrator for that, the final screen prints the
one command to run, `sudo loginctl enable-linger <you>`. Reason: without
lingering, the service lives only as long as one of your login sessions on that
machine (including the app's own tunnel) stays open.
5. **The app connects itself over SSH.** An `ssh -N -L` forward stays open
   between a fixed port bound to `127.0.0.1` on this computer and the port of
   the server. The result is that the machine exposes nothing to its network.
   Nothing like an account, a domain or a hand-typed code is needed either,
   because the app asks for a code through the tunnel and pairs on its own. The
   tunnel is reopened at app start and after any drop. During an outage the
   server's row under `Devices` flags it as unreachable and offers `Reconnect`.

Every step is repeatable, and running setup again on the same machine repairs
it. On the row, `Update` puts this app's own version beside the old one,
switches to it, and returns to the previous version when the new one refuses to
start. `Uninstall` stops the service and deletes the program, but the data stays
put
in `~/.zynai-server/data`. A server set up by an earlier version keeps its
folder; setting it up again links it at `~/.zynai-server` and renames its
service. If Zyn AI already runs on that machine on
port 8799 and was launched manually, the app attaches to that server without
changing anything.

In Advanced mode you also get fields for the SSH port, the install folder and
the server port, and
**Get the commands instead** shows the by-hand paths below.

For as long as the tunnel stays up, the server treats anything on this computer
that can reach the tunnel's local port as its owner. A program you run could open
that SSH connection itself, so this adds little on a personal machine. On a
computer that other accounts share, pick [Tailscale](#ways-in-in-detail) or a
server running with service trust.

Terminal access on the target machine is needed for the by-hand routes below.
Use them for Windows, Alpine, a machine with no systemd user session, or Docker
with a domain.

## Pick a way in

> **`npx zynai` does not work today**: the `zynai` package is not published to
> npm. That covers every `npx zynai` and `zynai@X.Y.Z` command on this page.

| You have | Run | Link it prints |
|---|---|---|
| HTTPS in front already (cloudflared, Caddy, nginx) | `npx zynai serve --public-url https://zynai.example.com` | `https://zynai.example.com/pair#code=…` |
| A domain name, and ports 80 and 443 open | `npx zynai serve --domain zynai.example.com` | `https://zynai.example.com/pair#code=…` |
| Tailscale on the server and your devices | `npx zynai serve --tailscale` | `https://<machine>.<tailnet>.ts.net/pair#code=…` |
| Only this network (home or office) | `npx zynai serve --lan` | `http://192.168.1.20:8799/pair#code=…` |
| Nothing at all (hosted service, not available yet) | `npx zynai account login`, then `npx zynai serve --tunnel` | Nothing yet: `--tunnel` needs that service |
| Only the phone app, from anywhere (hosted relay, not available yet) | `npx zynai login --relay`, then `npx zynai serve --relay` | a QR for the Zyn AI app ([Zyn AI Relay](phone-relay-server.md)) |

You can add `--lan` to any other way in. Plain `http://` suits private networks
alone, and the desktop app takes it for LAN and Tailscale
addresses and `*.local` names, and shows "Private network, unencrypted". It
the app turns down plain http for any address that is public.

## Golden paths

### With Node (`npx` or a global install)

> The `zynai` package is not published to npm yet, so `npx zynai` and
> `npm install -g zynai` do not work today. From a checkout of the source
> repository, which is private (after `pnpm install`), run `pnpm zynai` wherever this page says `npx zynai`.

This works on any machine running Node 24 or newer:

```sh
npx zynai setup                                        # once: AI access and a default model
npx zynai serve --public-url https://zynai.example.com  # or --domain, --tailscale, --lan
```

In a terminal, `serve` checks the address and prints a single pairing block:

```
Zyn AI 0.1.215 · server "hetzner-1"
data: /home/zynai/.zynai
Reach    https://zynai.example.com   ✓ answers as this server (11:04)

Pairing code   7KQ2-M9XD-H4TP   works once, until 11:14 · everything
Link           https://zynai.example.com/pair#code=7KQ2-M9XD-H4TP

  Desktop app   ＋ → Connect to another computer, paste the link
  Phone         scan with your camera or the Zyn AI app

  ▄▄▄▄▄▄▄ ▄ ▄▄ ▄▄▄▄▄▄▄   (QR of the link)
For a phone (chat and approvals only)   npx zynai pair --phone
New code later   npx zynai pair
Stop with Ctrl+C
```

Each way in prints its own Reach line, which ends like this:

- `--lan`: `http://192.168.1.20:8799   this network only, not encrypted`
- `--tailscale`: `… · your tailnet`
- `--tunnel`: `… · Zyn AI web address`

Paste the link in Zyn AI under `＋ → Connect to another computer`. The sheet
says which server it found (`✓ hetzner-1 · Zyn AI 0.1.215 · HTTPS`), and
**Connect to
hetzner-1** finishes. You can also type the address (`zynai.example.com`,
`192.168.1.20:8799`) and the pairing code, each in a field of its own.

Running `serve` without a way in creates no code and lists the ways in instead. Every
command the CLI prints starts the way you started it (`npx zynai`,
`zynai`, `pnpm zynai`, or `docker compose exec zynai zynai`), so you can
paste it as is.

### Already have `cloudflared`, `Caddy` or `nginx` in front

Point the tunnel or proxy at `http://127.0.0.1:8799` (webhooks use
`http://127.0.0.1:8800`). Keep the original `Host`, set `X-Forwarded-Proto`, and
make sure the event stream is not buffered (more in the
[details](#putting-a-proxy-in-front)). Then:

```sh
npx zynai serve --public-url https://zynai.example.com
```

Setting `ZYNAI_PUBLIC_URL=https://zynai.example.com` in the environment works the
same way. If the Reach line says
`✗ https://zynai.example.com doesn't reach this server`, the tunnel points
somewhere else. Fix that, then run `npx zynai account status` to check again.

### Docker on your computer or home network

Inside a clone of the source repository, run:

```sh
docker compose up -d --build            # the app answers at http://localhost:8080 on this machine
docker compose exec zynai zynai pair      # a code, and a sign-in link for this machine's browser
```

To pair other devices on the same network, publish the port on the network and
set the address they will use:

```sh
ZYNAI_BIND_ADDRESS=0.0.0.0 ZYNAI_PUBLIC_URL=http://192.168.1.20:8080 docker compose up -d
docker compose exec zynai zynai pair      # Link http://192.168.1.20:8080/pair#code=…
```

Reserve it for a computer sitting behind your router, since one reachable
through a public address would hand plain http to the entire internet. Other
choices are covered in the guide to [Compose on a single
computer](../deploy/local/README.md).

### `Docker` with your own domain

> **New installs stop for now**: no release image is published for the
> installer to use, only `latest`, a development build.

On a clean x86-64 machine running Ubuntu 22.04 or 24.04, a single command checks the
server, installs Zyn AI under `/opt/zynai` and ends with HTTPS on your
domain:

```sh
curl -fsSL https://raw.githubusercontent.com/Ayyappan9115/zyn-ai-releases/main/deploy/install.sh | sudo sh -s -- --domain zynai.example.com
cd /opt/zynai && sudo docker compose exec zynai zynai pair   # Link https://<DOMAIN>/pair#code=…
```

`--check` limits the installer to checking the server, and a second run of it repairs an install;
`sudo /opt/zynai/update.sh` updates, with a copy of the data first;
`--uninstall` stops the server and keeps the data. For the checks, the files it
writes and the outside contacts it makes, see
[Deploy on a VPS](deploy-vps.md#quick-start-one-command-on-your-own-domain).

A licence goes in with the install, as `ZYNAI_LICENSE_KEY` after `sudo` (it is
kept in `/opt/zynai/.env`). Save the licence in a file first, so it does
not show up in the history of your shell. The installer then tells you whether it accepted the key:

```sh
curl -fsSL https://raw.githubusercontent.com/Ayyappan9115/zyn-ai-releases/main/deploy/install.sh | sudo ZYNAI_LICENSE_KEY="$(cat licence.txt)" sh -s -- --domain zynai.example.com
```

Or add the licence later, without a restart. The server also reads `license.key`
in its data folder, checks it once a minute and takes a newer licence
immediately. A changed file is noticed within a minute, re-reads are spaced at
least 30 seconds apart, and the server re-reads on its own every hour:

```sh
cd /opt/zynai && sudo docker compose exec -T zynai sh -c 'umask 077; cat > "$ZYNAI_DATA_DIR/license.key"' < licence.txt
```

When several licences are on offer (`license.key`, `ZYNAI_LICENSE_KEY`, and the
last copy the server accepted, `license.last-good`), the one issued latest wins.
A file that is damaged, absent or older never removes the licence in force, even
across a restart. The problem is logged one time, and the licence in force
stays valid until its 14-day grace period ends. To remove a licence, delete
`license.key` and `license.last-good`, unset `ZYNAI_LICENSE_KEY`, and restart.

By hand, on any system with Docker. The clone needs access to the Zyn AI
source repository, which is private:

```sh
git clone https://github.com/Ayyappan9115/zyn-ai && cd zynai/deploy
cp .env.example .env                     # fill in DOMAIN, and ENGINES if needed
docker compose pull zynai                  # fetch the image
docker compose up -d
docker compose exec zynai zynai pair      # Link https://<DOMAIN>/pair#code=…
```

Caddy obtains the certificate by itself; see
[Docker (with HTTPS on your own domain)](#docker-with-https-on-your-own-domain).

### Keep it running (a service)

```sh
npx zynai service install --public-url https://zynai.example.com   # the same way-in options as serve
```

This writes a systemd unit, `zynai.service` (Linux), or a launchd agent,
`com.zynai.serve` (macOS), with the same options, and prints the `sudo`
lines that install it. When a service from an earlier release is installed
under another name, the printed lines stop and remove that one first, so two
never run against one data folder; `service uninstall` prints the lines for
both. Run from npx, it first
puts a copy of this exact version beside the data, because npm may prune its
npx cache. The service log never prints a pairing code. Get one with this
command:

```sh
npx zynai pair
```

### Podman (rootless, as a service)

> **This install isolates less than the Docker one.** The server shares the
> machine's network (Podman host network), which has three consequences:
>
> - A bot or tool that binds `0.0.0.0` is reachable on every network interface
>   of the machine, even the public IP of a VPS, no matter what `--local` says.
>   Bots also run unboxed, beside the folder where the engines keep their
>   logins.
> - Every loopback-only service on the machine is open to bots, for example
>   databases and the admin ports of other apps.
> - Any local account or process on the host counts as the owner when it talks
>   to the server's port, and may also reach a bot browser's local debugging
>   port.
>
> Use it only where you alone sign in, shielded by a host firewall (`ufw`,
> `firewalld`) that admits just what you intend to serve.

> **New installs stop for now**: no release image is published for the
> installer to use, only `latest`, a development build.

Linux and Podman 4.9 or newer are required. Run the command below as yourself,
with no `sudo`: it sets the published server image up as a systemd user
service:

```sh
curl -fsSL https://raw.githubusercontent.com/Ayyappan9115/zyn-ai-releases/main/deploy/podman/install.sh | sh
podman exec -it zynai zynai pair      # a code, and a sign-in link for this machine's browser
```

It writes a Quadlet unit, `~/.config/containers/systemd/zynai.container`,
that runs the image pinned by its digest. Running the installer again repairs
and updates it. systemd starts it again when it
dies or when its health probe stops responding. It also comes up at boot,
provided your user is allowed to run services while logged out. The installer
checks this and prints the single line for an administrator to run. It never
uses `sudo` itself:

```sh
sudo loginctl enable-linger "$USER"
```

The server uses the host's network, as `npx zynai serve` does. It
listens only on `127.0.0.1:8799`. A program on this machine counts as the owner
([Loopback trust](#loopback-trust-owner-or-service)), and nothing is forwarded
into a container. `--local` and `--lan` merely change which addresses the
server's own port answers on; they do not restrict other ports (see the warning
above). These options go after `sh -s --`:

| Option | Does |
|---|---|
| `--lan` | Peers on the local network can also reach the server's port, over unencrypted http and on private addresses only. Every device pairs. |
| `--local` | The default. Reachable from this machine alone. |
| `--port N` | Use another port when 8799 is taken. Hooks take the next one up. |
| `--public-url URL` | The https address a tunnel or proxy provides. Pairing links are built from it. |
| `--dir PATH` | Keep data and settings in a different folder (never the folder of a Docker install). |
| `--uninstall` | Stops the service and removes it. The data stays untouched. |

Running the command again repairs an installation without changing its version,
folder, data or settings, and restarts it only when something truly changed.
Omit `--dir` to keep the folder in use; a different `--dir` is refused. Beyond
that, it declines to run while `update.sh` is in progress or after an update that
was left unfinished, so run `update.sh` first.

| | Where |
|---|---|
| Data (chats, settings, engine logins) | `~/.local/share/zynai/data`, owned by your user on the host |
| The server's settings | `~/.local/share/zynai/server.env`. Apply a change with `systemctl --user restart zynai` |
| Log | `journalctl --user -u zynai -f` |
| Status | `systemctl --user status zynai` |

**Update.** `~/.local/share/zynai/update.sh` updates to the stable
version. `--version X.Y.Z` picks another version and `--check` only looks. It is
the same `deploy/update.sh` as for Docker installs. It fetches the image pinned
by digest, halts the service, snapshots the data into a Podman volume and
verifies that snapshot, switches the unit over to the new image and starts it
again. Then it polls until the server responds and is able to launch a bot. Should that check
fail, the old image and the data copy go back. `update.sh --rollback` goes back
after a successful update. Run it as your user, with no `sudo`. The app's
`Update server` button is not wired to this install type yet, so run
`update.sh` yourself. When the old version has no digest, rollback goes by a
local tag instead, and it names the
copy it kept on this machine, `zynai-before-update:local`, in the
unit and `.env`. Running the installer again never fetches anything by that
name: it pins the copy to the digest it carried, or leaves it untouched and
reports that until the following `update.sh`.

**Uninstall.** Run the one-liner again with `--uninstall` appended; the data is
kept. Inside the container, certain files may be owned by other user ids, so remove
it through Podman: `podman unshare rm -rf ~/.local/share/zynai`. The
data copy kept by the last update is a Podman volume. List it with
`podman volume ls --filter label=com.zynai.role=update-backup`.

**What rootless does not do.**

- Bot sandboxing (bubblewrap) is disabled here, because the published server
  image lacks bubblewrap. Bots run inside the same container as the server and
  its data, just like the Docker image, so reserve it for a machine only you log
  into. Bubblewrap can in principle work in a rootless container, given the
  repository's seccomp profile `connector/profiles/seccomp-zynai-home.json` and a
  `/proc` that is left unmasked (`--security-opt unmask=/proc/*`). The box's
  self-test then reaches 31 of 32 checks, with the kernel keyring still
  reachable. This install configures neither.
- The bots' browser runs Chrome for Testing with `--no-sandbox`, container-wide
  like any container setup, with the container being the boundary. No other flag
  is needed: the built-in browser launches and renders pages.
- It does not terminate HTTPS: front it with Caddy, a tunnel or Tailscale, and
  supply `--public-url`.
- Per-bot private desktops (the config section is still called `localVm`) rely
  on the Podman socket, and this install provides none. The full stack that
  includes them is in [deploy/podman](../deploy/podman/README.md).

This was verified only under `Ubuntu 24.04 x86-64 / Podman 4.9.3` with
`kernel.apparmor_restrict_unprivileged_userns=1`. No other combination was
exercised. Further distros on Podman 4.9+ (RHEL 9.4; Podman 5 under Debian 13
and Fedora), SELinux-enforcing hosts and ARM64 are untried.

## Troubleshooting

| You see | It means | Do this |
|---|---|---|
| "That's a pairing code. The server's address is needed too, like http://192.168.1.20:8799." | A code went into the address field. | Type the server's address in the first field; the code moves to its own field. |
| "http://… sits on the open internet without encryption, so others could read your chats. Use its https address instead, or put HTTPS in front of it (cloudflared, Caddy or Tailscale)." | The link points at a public host over unencrypted http. | Use its https address. Otherwise add HTTPS yourself: `--public-url` behind cloudflared or Caddy, `--domain`, or `--tailscale`. |
| "This points at this computer (127.0.0.1), not at the server." | A link to `127.0.0.1` or `localhost`, which is the computer you're on. | Use the address other devices reach the server at: run `zynai pair` on the server, or choose a way in. |
| "192.168.1.20:8799 isn't reachable. Make sure the server is running and that this computer can reach it." | Nothing answers there. | Start it with a way in (`serve --lan` for this network), and check a firewall allows the port. |
| "zynai.example.com doesn't exist yet." / "…certificate isn't valid yet." | DNS or the certificate isn't ready. | Wait for the DNS record, or give a new server a minute. |
| "Something answers at that address, but it's not a Zyn AI server." | Something else answers there, often a proxy pointing at the wrong port. | Point it at `http://127.0.0.1:8799`. |
| "That's a sign-in code from an email…" / "That code is for the phone app…" / "That's a script key…" | The wrong kind of code. | On the server, run `zynai pair` for a 12-character pairing code. |
| "Too many codes were wrong. You can try again at 11:19." | Five wrong codes in five minutes from one address. | Wait until then, or make a new code. |
| `Reach    ✗ https://… doesn't reach this server (connection refused).` | Your tunnel or proxy doesn't reach port 8799. | Point it at `http://127.0.0.1:8799`, then run `zynai account status`. |
| `Reach    ✗ https://… answers as a different server.` | The address leads to a different Zyn AI server. | Aim the tunnel at this machine's port. |
| `Reach    … https://… doesn't answer yet` and a note about `--domain` | DNS does not point at this host yet, or ports 80 and 443 are blocked. | Correct the A record and open both ports. The certificate then arrives by itself. |
| `--lan: this machine has no private network address…` | A VPS that has only a public address. | Use `--public-url`, `--domain` or `--tailscale`. |
| `tailscale: your tailnet does not hand out HTTPS certificates, so the server listens on http://… itself` | Tailscale cannot do HTTPS yet, so the server serves plain http on its own tailnet address. That works, and only your tailnet reaches it. | To get an `https://` address, turn on HTTPS Certificates in the admin console at `https://login.tailscale.com/admin/dns`, then run `serve --tailscale` once more. |
| `No Zyn AI server is running here. Start it: … serve` | `pair` found no server on this port. | Start one, or pass the server's `--port` and `--data-dir`. |
| `Get a pairing code: zynai pair` and no code | The server runs as a service or under `docker compose logs`, where codes stay out of logs. | Run that command in a terminal. |
| "This shared server takes no pairing commands from this machine." | The server runs with `ZYNAI_LOOPBACK_TRUST=service`. | Let people sign in with their email (`zynai access add you@example.com`), or pair from a signed-in admin's Settings. |

## Reference

Everything after this point goes through each part one by one.

## What works headless (and what doesn't)

These run fully on a server:

- Each engine CLI (Claude, Codex, bring-your-own ACP engines), installed and
  signed in on the server itself, plus Grok Build, which has nothing to install
  and signs in through its own link.
- Conversations, rooms, coordination between bots, and routines, which keep
  running with every laptop closed. That is the point of a server.
- Connected apps and custom MCP servers, webhooks, and shared team memory.
- Computer use on cloud desktops (the bot's own VPS). Private desktops need a
  Docker or Podman that the server itself can reach, which the published Docker
  image cannot.
- Text-to-speech with a key, plus the web UI, which the server hands out itself.

- web browsing for bots, once the server has a browser installed
  (`npx zynai browser install`, or nothing to do in the Docker image,
  which already ships the browser engine). Every bot is given a separate long-lived session of its own.
  Watching it live from the app is the next step.
  A bot's browser can reach the open internet and any dev server the bot itself
  launches, but not this server's own network or other services, unless they are
  listed in `browserEngine.egress.allow`. The page
  [what a bot's browser is allowed to reach](browser-packaging.md#what-a-bots-browser-can-reach)
  has the details.

For now, only the desktop app has these (Mac or Linux build required):

- dictation or voice input, and control of the host desktop

## Ways in, in detail

`npx zynai start` (or plain `npx zynai`) is the guided start. It
connects an AI on a first run (a provider, then a model) and, if you like, a
phone. Afterwards the workspace opens in this computer's browser. `setup` on
its own only configures. `start` starts with the choices setup saved and opens
the browser. `serve` asks nothing: it starts from the saved configuration plus
the flags you pass, which suits services and scripts. For the choices, see the
[setup guide](cli-onboarding.md). The npm package ships no
engine CLIs (`claude`, `codex`, …); for the supported ones, `setup` can do the
install and the sign-in. Run setup, the engine logins and the server as one and
the same unprivileged user, because each engine
credentials live in that user's home, not all under `.zynai`. For a
Linux service, see the [VPS guide](deploy-vps.md#before-you-start) for the
service account, the engines, and the libraries a browser needs. After installing browser libraries
as administrator, run `npx zynai browser install` as the service user
too.

- **`--public-url URL`**: for setups where HTTPS is already handled in front of
  the server. The address can be https, or http within a private network. Once
  running, `serve` fetches `URL/.well-known/zynai/environment` and reports whether the answer
  contains this server's own id. Either way, the pairing link is built from that
  address.
- **`--domain NAME`**: start by pointing your domain's A record at this host,
  and leave ports 80 and 443 open. A pinned Caddy build is downloaded once into
  the server's data dir, and the server runs it as a child process using the
  very Caddyfile of the Docker stack. Caddy takes care of getting and renewing
  the Let's Encrypt certificate. On Linux, binding ports 80 and 443 without root
  needs a single privilege grant: if Caddy is refused, run once the `setcap`
  command that `serve` prints.
- **`--tailscale`**: requires that you are signed in to Tailscale. Without HTTPS certificates on the
  tailnet (admin console, DNS page), or when `tailscale serve` is forbidden for
  this user, the server falls back to listening on this machine's tailnet
  addresses, reachable at `http://<name>:<port>`; tailnet peers get an answer
  only if they use that exact name.
  When certificates are available, `serve` first checks that no other Zyn AI
  server responds under this machine's name and then starts
  `tailscale serve --https=443 http://127.0.0.1:8799` in the foreground, so the
  share disappears once `serve` stops. Port 443 being occupied makes it try 8443
  and after that 10000. On a computer that has a private-network interface address, the server
  additionally listens on `http://<name>:<port>`, which keeps previously saved
  addresses working. When a run crashes and leaves its share behind, the next
  start removes it, guided by a marker file in the data dir. Shares you set up
  by hand are left alone. Only tailnet devices can reach it.
- **`--lan`**: the server binds every IPv4 address, yet it drops any connection
  with a local or remote end outside the private ranges (`10/8`,
  `172.16/12`, `192.168/16`, `100.64/10`, loopback and link-local). The address
  placed in the link belongs to this network and is looked up anew whenever a
  code is made, so switching to another Wi-Fi requires no restart. VPN tunnels,
  virtual-machine networks and Docker bridges are skipped. Should no private
  address exist, the server reports that and remains on loopback. Plain http
  carries no encryption, which makes it suitable for a trusted network only.
- **`--tunnel`** (not available yet: the hosted accounts and tunnel service it needs is not running): `npx zynai account login` will reserve an address
  for this machine (an emailed code signs it
  in).
  `serve --tunnel` publishes it through a Cloudflare tunnel, the kind the desktop
  app relies on for its companion. The first run fetches `cloudflared` (version
  and digest pinned) into the data dir. Only tunnel traffic gets in, and visitors
  must still pair: the tunnel enters through its own listener, which the server
  regards as sitting behind a proxy and never as the owner. On that listener,
  JSON replies of 1 KB or larger are gzipped whenever the client allows, while
  the loopback port never compresses.
  `npx zynai account logout` releases the address. The account credentials
  live in `~/.zynai/tunnel-account.json` (mode 0600). Started from a
  fleet machine or container, where nobody can enter a mailed code? Set
  `ZYNAI_INSTALLATION_CREDENTIAL` to the installation credential the fleet
  issued, and `login` is skipped. Both the address and the connector token are
  obtained on every start, with nothing persisted. If the credential is refused,
  the start aborts with an explicit message instead of serving locally only.

Later: `npx zynai pair --label "Kitchen iPad"` for another device
(add `--phone` for a device allowed to chat but not to change settings), and
`npx zynai devices` to see or sign them out. `zynai serve` is a
plain foreground process. To keep it going unattended, either run `service
install` (covered earlier) or set up the unit from the [systemd
example](deploy-vps.md#keep-it-running). Restarting the service does not fetch
updates automatically.

## Connect ChatGPT from the browser

To connect Codex in a browser, you need Full access pairing and a Codex CLI that
is already installed. No terminal is involved. Go to
`Settings → AI → Providers → Codex → Connect ChatGPT`. On the server, Zyn AI
starts `codex login --device-auth` and shows you a code that works once. Pick
**`Open ChatGPT sign-in`**, type the code into OpenAI's page, and sign in as
yourself. Once you finish, Zyn AI notices and reloads the model list. An
expired code can be replaced with a fresh one, and **Cancel sign-in** drops the
attempt.

Install Codex on the server first; it runs under the same OS account as Zyn AI. Your password never passes through Zyn AI. Codex keeps its credentials on the
server, so treat server access and backups with care. Device-code sign-in might need enabling in ChatGPT Settings → Security,
or by the workspace admin;
[OpenAI's headless authentication guide](https://learn.chatgpt.com/docs/auth#login-on-headless-devices)
explains how. Subscription limits stay in force. For now only Codex offers this
in-browser flow, while the other providers keep their own ways to sign in.

Once connected, Settings shows the account email whenever Codex can provide it.
To switch accounts, open the link `Manage account or sign out` below that line,
choose **Sign out**, and confirm the dialog titled `Sign out of ChatGPT?`. On the
server, Zyn AI runs `codex logout` as that same user and confirms the outcome
with `codex login status`. Stop any running Codex tasks before signing out,
since new ChatGPT tasks need a connected account and signing out does not cancel
work already underway. API-key logins are not removed. A sign-in that is already underway in
another browser cannot be taken over from here. Complete it, or cancel it, in
that other browser.

## Connect a custom domain in Settings

On a server you run yourself (Advanced mode, a browser paired with Full access),
open `Settings → Overview → Address`. It merely records and checks an address;
it is not a DNS or hosting service. Typing the domain brings up a small DNS record card
with copy buttons for the fields **`Type`**, **`Name / Host`** and
**`Value / IP`**. Because the full hostname is displayed, a provider that adds
the zone on its own should be given only the relative label, or `@` for the apex
of the zone. The
server and proxy instructions sit under **Advanced server setup**.

The address comes from this server's network interfaces. The browser, a tunnel
hostname and IP-echo services are never used for it. It appears only when exactly
one unambiguous public IPv4 exists. If containers, NAT or several public
addresses get in the way, an administrator can
set `ZYNAI_PUBLIC_IPV4` to the public IPv4 of the HTTPS proxy and restart Zyn AI.
Treat the IP shown as a hint only. It proves nothing about reachability: the
verification step still covers HTTPS and the workspace identity. When the IP is
absent or invalid, the page sends the person to an administrator and does not
make up a DNS value. Setting up the domain takes three steps:

1. **DNS:** create an **A** record from the chosen name to the server's public
   IPv4. Add an **AAAA** record only when IPv6 truly reaches this same server.
2. **HTTPS:** terminate it in a reverse proxy such as Caddy. The reference is the
   [supplied Caddyfile](../deploy/Caddyfile); the sample shown in Settings fills
   in your real app and webhook ports. Whatever proxy you use must keep Zyn AI
   on loopback, pass on the original Host and proxy headers, and leave event
   streams unbuffered. Caddy needs inbound 80 and 443 to run its normal
   certificate routine. In containers, use the Docker recipe further down so
   Caddy can see the loopback listener.
3. **Connect:** type `bots.yourcompany.com` (a bare `https://` origin also
   works) and press `Connect domain`. Zyn AI verifies HTTPS and the workspace
   identity at that name before storing anything. A wrong name leaves the
   current address untouched.

A saved custom address takes priority over the configured public address when
Zyn AI makes **new server pairing links**. Removing it restores the fallback,
when there is one. Neither action touches DNS, the proxy, bots, conversations or
live sessions. A different browser origin has to be paired again, so keep the
old tab open until the new address works. The setting does not change
`ZYNAI_WEBHOOK_PUBLIC_URL`, existing webhook URLs, or the desktop companion's
managed connection. It is meant for self-hosted servers and does not touch the
managed phone endpoint of the desktop app.

## `Docker` (with HTTPS on your own domain)

Looking for a single rootless Podman engine that runs the server, Caddy and each
bot's desktop? The optional [full-stack Podman
recipe](../deploy/podman/README.md) (Windows/WSL2 and Linux x64) covers it,
apart from the Docker deployment described next.

If you only want Docker Desktop on your own computer, or Tailscale-only access
without a public domain, the simpler fit is the [Compose setup for local
use](../deploy/local/README.md).
By default it serves `http://localhost:8080`, and a `.env` file can override its
settings.

On Ubuntu, the [installer](deploy-vps.md#quick-start-one-command-on-your-own-domain)
sets this up with one command, keeping the data in `/opt/zynai/data`.
What follows is that same setup carried out by hand.

One tenant is a single container running the server together with Caddy, which
handles HTTPS. You need Docker with Compose, a DNS name that points at the
machine, and
ports 80/443 open. The clone needs access to the Zyn AI source repository,
which is private.

```sh
git clone https://github.com/Ayyappan9115/zyn-ai && cd zynai/deploy
cp .env.example .env                     # DOMAIN has to be set
docker compose pull zynai                  # fetch the image
docker compose up -d
```

That starts `ghcr.io/ayyappan9115/zyn-ai:latest`, a development build. It
is not for a server you rely on, and there is no `stable` version yet for
`./update.sh` to move to. To build from your checkout instead:
`docker compose up -d --build`. The
build needs about 6 GB of memory, so with less RAM, add swap beforehand or pull
the published image instead.

Sign each engine CLI in inside the container (the `data` volume keeps those
logins across restarts and image upgrades), Then, to get your first device
connected, create a one-time code:

```sh
docker compose exec zynai claude                  # repeat for each CLI listed in ENGINES
docker compose exec zynai zynai pair             # prints a code, a link and a QR
```

Put the link `https://<DOMAIN>/pair#code=…` into Zyn AI via
`＋ → Connect to another computer`, or open it in a browser, and the device is
paired. For what a session is, see the section "Using it from your computer".
Webhook URLs of the form `https://<DOMAIN>/hooks/wh_…` need no session. That
address is the base the app shows on new hooks, because the stack sets
`ZYNAI_WEBHOOK_PUBLIC_URL`.

To adapt the stack, it helps to know what each file does:

- [`Dockerfile`](../Dockerfile) builds the UI and a self-contained server bundle
  and runs both as an unprivileged user with `HOME=/data`. To build engine CLIs
  into the image, pass `--build-arg ENGINES="…"` (or set `ENGINES=` in `.env`).
- [`deploy/docker-compose.yml`](../deploy/docker-compose.yml) runs Caddy in a
  container of its own, which talks to the server across two Unix sockets in a
  shared in-memory volume (`ZYNAI_TUNNEL_SOCKET`, `ZYNAI_WEBHOOK_SOCKET`), so the
  the server itself binds to loopback only, and a request reaching it by way of
  Caddy is counted as remote, just as with any proxy. Caddy does not join the server's
  network. The reason is that after a restart of the server container (crash,
  `docker compose restart`, `stop zynai`) it is placed in a different network, and
  a Caddy that had shared the old one would go on rejecting HTTPS there while
  both reported healthy.
- [`deploy/Caddyfile`](../deploy/Caddyfile) ends TLS and passes on the real
  `Host` along with `X-Forwarded-For` and `X-Forwarded-Proto`. Sign-in is handled by
  the server's own pairing. Caddy adds no password, because that would lock out
  clients that send their own `Authorization` header; if you want another layer,
  put a tailnet or a firewall in front.

To update a source build, run `git pull && docker compose up -d --build`.
With a published image, run `git pull && ./update.sh` instead. The script saves
a copy of your data first, then launches the stable build; if that build never
reports healthy, you are returned to the earlier release with your data as it
was. Back up the `data` volume, since all
state lives there: chats, routines, engine logins and paired sessions. Each step
is laid out in the [step-by-step breakdown](deploy-vps.md#update).

Each new Stable release of the published image ships the newest Chrome for
Testing. A source build holds on to the Chrome (and any `ENGINES`) of its first
build: those layers lie under the app, so code changes leave them cached. A
rebuild with a new tag brings current versions:

```sh
docker compose build --build-arg CHROME_CACHE_TAG=$(date +%F) zynai
docker compose up -d
```

## Running on a container platform (`Railway`, `Render`, `Kubernetes`, `Cloud Run`)

Container platforms run the image's own command, skip `--init`, and usually
provide a 64 MB `/dev/shm` as well as a limit on the number of processes the
container may
hold. The server image (`ghcr.io/ayyappan9115/zyn-ai`) is built for that:

- **The image ships its own init process.** tini is set as the entrypoint and
  reaps whatever processes bot engines, browsers and shell commands abandon.
  Without an init they accumulate as zombies until the container hits its limit,
  after which no new process can start, and bots fail on `spawn EAGAIN`. Leave
  the image's entrypoint in place when you set a start command. Should the
  platform override it, the server logs one line at startup saying so and
  restarts itself under the image's tini, which stays process 1. A platform init
  on top (`docker run --init`, Compose `init: true`) does no harm. Any command
  passed to the container runs as
  written, so start it with `zynai …` or `node …`
  (`docker run --rm ghcr.io/ayyappan9115/zyn-ai zynai --version`):
  a bare `--version` or `dist-server/zynai.js`, which older images
  passed on to Node, do not start.
- **Chrome wants no larger `/dev/shm`.** If `/dev/shm` is under 512 MB, the
  browser that bots use keeps its shared memory in `/tmp` instead, so there is
  nothing to set up. `/tmp` is slower, and on platforms where it lives in memory
  (Cloud Run) it eats into the container's memory allowance. A 512 MB
  `/dev/shm`, where the platform lets you set one, avoids both drawbacks.
- **Mount a volume on `/data`.** Engine logins and every piece of Zyn AI state
  are kept there.
- **Give the platform a way in.** Inside the container the server listens on
  `127.0.0.1`, which a proxy living outside the container cannot reach. Any one
  option below fixes that:
  - `ZYNAI_LAN=1`: the server listens on every IPv4 address, on `ZYNAI_PORT`
    (8799 by default, so point the platform at that). A connection whose end is
    non-private (`10/8`, `172.16/12`, `192.168/16`, `100.64/10`, link-local) is
    still dropped. An ingress controller (say, in a Kubernetes cluster) that
    reaches the container across a private network is therefore served, but one
    coming from a public address is turned away. Find out which of these your
    platform does. All requests through it count as remote and must pair.
  - A proxy beside the server (a sidecar in one Kubernetes pod, or inside a
    single Cloud Run service): mount one shared in-memory volume into both, and
    set
    `ZYNAI_TUNNEL_SOCKET` to a socket in it, and point the proxy at that
    socket, which is how [the Compose setup](#docker-with-https-on-your-own-domain)'s
    Caddy reaches it. Alternatively, a sidecar may use `127.0.0.1:8799`, but it
    must then add `X-Forwarded-For` to every request (Caddy does so itself),
    because a request that originates on loopback, lacks a forwarding header and
    carries a loopback `Host` counts as the server's owner.
  - An outbound tunnel, so that nothing has to reach the container:
    `zynai serve --tunnel` as the start command, once its hosted service runs
    (not available yet; see [`--tunnel`](#ways-in-in-detail)).

**Process and memory budget.** A container's process limit
(`pids.max`; Docker `--pids-limit`, Kubernetes `podPidsLimit`) counts threads
too, not only processes. A working bot carries an engine plus small helper
programs for its tools, so budget like this:

| Part | Processes | Counts toward the limit | Memory |
|---|---|---|---|
| Server alone | 3 | roughly 20 | roughly 1 GB |
| Per working bot | 6 or more | roughly 45, and higher while it runs commands | roughly 700 MB |
| Per open browser | roughly 13 | roughly 170 | roughly 400 MB |

Count bots by a ten-minute window: once a bot finishes a turn, its engine stays
loaded for another ten minutes. Allow extra headroom for the commands bots
launch, roughly 80 for each working bot.

| Busy bots | Process limit to request | Memory |
|---|---|---|
| 5 bots | 1,024 processes | 6 GB |
| 10 bots | 2,048 processes | 10 GB |
| 20 bots | 4,096 processes | 18 GB |
| 34 bots | 4,096 processes | 28 GB |

Two open browsers are already included in those limits. The server starts more of
them whenever limits allow (up to 40% of the process cap, and 40% of the memory
go to browsers; `ZYNAI_BROWSER_MAX_RUNNING` sets the number instead), and each
new browser likewise queues for room for its processes, just like a turn. A
platform with a fixed cap below the row you need still works: the server runs
fewer bots at once and queues the rest.

**Turns wait for room instead of failing.** Given a container with a memory or
process cap, the server postpones a turn whose engine would not fit and starts it
automatically once space frees up:

- The measurements come from the container's own cgroup values (`memory.max`,
  `pids.max`, v1 or v2) plus current usage. Host-wide totals are never consulted.
- Before postponing a turn, the server closes any engine that no turn is using.
  Otherwise an idle engine stays loaded 10 minutes for the conversation you are
  in and 30 seconds for unwatched work (a teammate's task, a routine). Idle
  engines never exceed what fits alongside the working ones.
- A postponed turn says so in its chat with this notice, placeholders as shown:
  `Waiting for room on this server. In progress: {running}. Ahead in line: {ahead}. It starts on its own once there's room.`
  The notice repeats every ten minutes. A routine run queues the same way, and
  the routine itself is not disabled by it.
- A bot's browser opens only if its processes fit inside the process cap. An open
  browser counts at full size for its whole lifetime, so one opened in the middle
  of a turn can't be overlooked. With no room, the browser call blocks for up to
  20 seconds and then tells the bot the machine is near its ceiling, so the call
  should be retried later.
- If the OS refuses to start an engine regardless (`spawn EAGAIN`, `EMFILE`,
  `ENOMEM`), or the kernel kills an engine for lack of memory, that is the server
  being short, not the AI misbehaving. Nothing is handed to any backup AI, and no
  Chief is consulted. The chat gets a single line, and the turn restarts itself
  once after roughly 30 seconds, queued behind the same wait. Only a second
  failure reaches the person. Failures with their own named cause (usage limit,
  sign-in) are always shown unchanged.
- A fresh engine that stays silent for over 90 seconds is stopped by the same
  rule, but only while the server lacks room (process cap nearly full, a start
  was refused since the engine began, or memory is short), and only after the
  engine and everything it spawned have stopped using CPU. A slow first start,
  for example an engine still being installed by `npx`, is left to finish or time
  out on its own.

`ZYNAI_TURNS_MAX_RUNNING` sets how many turns run at once on the whole server:

| Value | What it does |
|---|---|
| unset | Inside a container that has a memory or process cap, the figure is worked out from those limits (see just below). Anywhere else, there is no limit. |
| `auto` | Always the worked-out number, with or without a container cap, on any self-hosted server. |
| a number you set | Exactly that many turns run side by side. The live memory and process checks still apply. |
| `off` or `0` | Turns never wait. |

Two figures decide the worked-out number, and the lower one wins. One takes the
memory limit, subtracts a tenth of it (never less than 320 MB), and divides what
is left by 700 MB per engine. The other takes the process limit, subtracts a
tenth (at least 32) and 40 more for the server itself, and divides by 60. For
example, a 4 GB container runs 5 turns and 8 GB runs 10, while a process cap of
512 gives 7, 1,024 gives 14, and 4,096 gives 60. The desktop app disregards the
setting altogether, and a Zyn AI Cloud follows its own rules.

On Kubernetes, a pod's `podPidsLimit` sits above the container, out of the
server's sight. So the server learns the limit from the first refused start and
keeps turns under that count for the next half
hour; set `ZYNAI_TURNS_MAX_RUNNING` to a number to avoid that first refusal.

**Reading how close the server is.** When it starts, the server writes one log
line summing up what it detected, such as
`processes: process 1 is an init; limits: processes and threads 512, memory 4096 MB, ulimit -u unlimited, /dev/shm 64 MB`.
Further lines follow the first time use crosses 80% of the process limit, the
first time it passes 80% of the memory limit, and the first time more than 20
dead processes await collection (meaning the container has no init).
`GET /api/diagnostics/performance`, and likewise the performance section of a
problem report, includes a "Process room" block. It names who process 1 is and
the limits, and counts processes, threads, zombies and open files, now and at
their peak since start (engines split by kind, the browser, tool servers,
commands, and an other bucket; one sample per minute, plus the kernel's exact
high-water marks where cgroup v2 offers them). It also reports the turns running
and waiting, the longest wait so far, and start-up tallies: turns that had to
wait, starts refused by the system (per error code), engines that failed to come
up, and processes force-stopped or outliving their turn. It contains only
numbers and fixed words, and nothing such as a command line, a path, a bot's name
or its messages.

**Per bot.** In that report, each bot also gets its share, derived from that one
process list (nothing extra is done per bot): processes, threads, resident
memory (now and at peak since start) and CPU time. It covers the engine, whatever
the engine spawned (including leftovers that outlived the turn, found through
the engine's process group or session) and the bot's own browser. Any engine or
browser shared by several bots (one engine process serving several bots, a
browser profile that several bots use) is tallied a single time as shared and
never against one bot. The report lists the ten bots using the most memory, and
`GET /api/diagnostics/bots` (admin only) returns all bots. Bot ids and numbers
are all it carries.

**Idle engines close sooner when room gets tight.** A conversation's engine
stays loaded after its turn (10 minutes by default, `ZYNAI_SESSION_IDLE_MS`;
30 seconds for work nobody is watching), and its browser stays open for an idle
period too. One process serving several bots is recycled one minute after its
last session (`ZYNAI_ACP_SHARED_RECYCLE_MS`; this one stays fixed). Where turns
they wait for room, the time an engine is kept for a conversation and a browser's
idle time get shorter as memory or the process cap fills up, down to a tenth at
the lowest and with a floor they never drop under. Engines already kept are
rechecked every few seconds. Whenever a new turn or browser has to wait for room,
the longest-idle engine is closed.

**One bot's memory.** In places where turns can wait for room, the server tracks
each bot's memory use against double its fair portion (the memory divided by the
permitted simultaneous turns), with a floor of 1,900 MB and a cap of 80% of the
memory, per engine the bot has running (a bot with a few open conversations is
allowed that amount apiece). Out of the box it only notes a bot that stays above
the line (30 seconds, or less while memory is scarce). The bot id, memory
consumed, the measuring method, the limit, its engines and the remaining room are
written to the server log and health report. No process is stopped. To have the
server act, set `ZYNAI_BOT_MEMORY_MAX_MB` to a number of MB (any Linux host,
the desktop app included). With `off` the watching stops, and `auto` (watch only)
is the default. Even when it acts, the server does so only while memory is short,
aims at the biggest consumer alone, and goes step by step: first it stops the
bot's leftover processes and idle engines, and then, if a fresh measurement still
shows an excess, its biggest busy engine. Each time an engine is stopped, the
conversation behind it also gives up its browser once that turn lets go of it. The turn
concerned ends with a line saying the bot exceeded the per-bot memory cap of this
computer for one bot. This kind of stopping spares engines and browsers that
several bots share, as well as any process other conversations can join.
On a Team Cloud, closing is limited to the stopped conversation's browser; other
members' browsers for that same bot stay open. Observation works from the
process list. At start-up the server also logs if the host has a delegated
cgroup or a systemd scope available, though nothing uses them yet.

**Bots' cloud desktops do not count.** A bot's cloud desktop, which lives on its
own VPS, runs there and not inside this container. Neither its desktop nor its
browser takes any of the container's processes or memory; the only browser
running inside is the built-in one described earlier.

## From source

Prerequisites: Node 24+, pnpm, and an agent CLI (one is enough) that has been
set up and logged in on that server.

```sh
git clone https://github.com/Ayyappan9115/zyn-ai && cd zynai
pnpm install

# pick a data folder, then start the server
ZYNAI_DATA_DIR="$HOME/.zynai" ZYNAI_PORT=8799 \
  node --experimental-strip-types server/index.ts
```

For something durable, the CLI can write the service for you:

```sh
npx zynai service install --domain zynai.example.com   # or --public-url, --tailscale, --lan
```

It renders a systemd unit on Linux, or a launchd agent on macOS, that runs the
same `zynai serve …` with your options, restarts it if it stops, and,
for `--domain` the unit is given permission to open ports 80 and 443 without
root. That file is saved beside your data, and the pair of commands that
installs and starts it is echoed back (`sudo` is required on Linux).
`zynai service uninstall` prints the reverse. Run from `npx`, it
first puts a copy of that exact version into `<data dir>/app/<version>`.
Because npm can purge its npx cache, the unit refers to that copy. A service is
not a terminal, so it never writes a pairing code to its log, and you should run
`npx zynai pair` when you need one.

Engine CLIs take their logins from the service user's home, so sign each one in
from **Settings → AI → Providers** (the section is described below), or as that
same user in a terminal, before relying on unattended routines.

## Installing the engines without a terminal

Engines installed through an npm package (`Claude Code`, `Codex`, `OpenCode`,
`MiniMax`, `pi`) can be set up and updated in **Settings → AI → Providers**, as
long as npm is on the server's PATH. Zyn AI runs `npm install -g` under its own
user, aimed at `<data dir>/tools/npm`, so sudo is never involved and no global
prefix is touched. That folder is placed first on the engines' PATH, so the copy
that Zyn AI installed is what bots execute. Which package gets installed is
settled by the engine's built-in install descriptor, never by anything the
browser sends. Engines
set up with a `curl | bash` script have to be installed beforehand.

## Provider keys, billed per token

Workspaces that would rather pay per token than make each user log in can store
the keys everyone runs on under **Settings → AI → Other services**. Keys can only
be written. The page displays only connected or not, plus a **Test** button that
makes a single read-only call from the server to the provider.

- **Anthropic API key**: with one stored, all Claude bots run on it and Claude
  Code gives the usage ledger the true per-turn cost. Nobody needs to log in, and
  `Settings → AI → Providers` shows the label `workspace API key` instead of a
  person. Removing the key returns to personal logins. The server's own
  `ANTHROPIC_API_KEY` variable is deliberately ignored; use the
  page, `config.json`, or `ZYNAI_ANTHROPIC_API_KEY`.

- **OpenAI-compatible API key and base URL**: the base URL defaults to
  OpenRouter. Groq, Together, any gateway, or `https://api.openai.com/v1` to reach
  OpenAI directly are alternatives. It drives the OpenAI-compatible engine. Codex
  deliberately offers no key route and always signs in with a personal ChatGPT
  login.
- **xAI API key**: used by the Grok API engine as well as xAI image generation.

Each saved key is sent only to its matching engine, and only to the workspace's
configured endpoint. An engine entry in `config.json` that has its own base URL
or key (such as a router or proxy) is never given it.

**OpenCode is the exception to the rule that the server's environment is
otherwise not read.** Just as `opencode` in a terminal does, it takes provider
keys from its environment (`ANTHROPIC_API_KEY`, `OPENAI_API_KEY`,
`GEMINI_API_KEY`, `GOOGLE_API_KEY`, `KIMI_API_KEY`, `MOONSHOT_API_KEY`,
`MINIMAX_API_KEY`) and lists those providers' models, with charges going to that
key. This happens only when the server's environment belongs to one person: never
on Zyn AI Cloud, on a hosted team workspace, on an organisation-managed desktop,
or on a server whose sign-in list admits other people (any user, a second admin,
or a whole domain). Providers added through `opencode auth login` are usable on
every server.

## Many client workspaces on one server

`zynai fleet` runs one workspace per client on a single Linux server,
each workspace gets its own OS user and its own systemd service,
`zynai@<name>`, on
loopback ports of its own. Each also has a separate data folder, branding,
sign-in list and provider key, and is served at `<name>.<your domain>` through
the system Caddy. One workspace's bots cannot read another's files or call its
API, because the data sits inside a private home directory. The unit also gets
no new privileges, a read-only system and a `/tmp` of its own, while an nftables
rule limits the ports of each workspace to its own user, plus Caddy and root.

Run this a single time as root, with the package installed for good and a
wildcard DNS record (`*.example.com`) aimed at the server:

```sh
zynai fleet init --domain example.com
```

That command writes the template unit, the network fence and its unit, and the
workspace folders, and adds the line `import /etc/caddy/zynai.d/*.caddy` to
`/etc/caddy/Caddyfile`. Then per client:

```sh
zynai fleet create acme --admin owner@acme.test --member @acme.test \
  --anthropic-key-file /root/acme-anthropic.key --brand /root/acme-brand.json \
  --memory 1G --cap 50
zynai fleet users acme add bob@acme.test --chat-only
zynai fleet list
zynai fleet suspend acme      # 503 page, service stopped; resume undoes it
zynai fleet upgrade           # new release, then every running workspace restarted in turn
zynai fleet delete acme --yes # add --keep-data to keep the home folder
```

Giving `init` the flag `--operator USER` (the Unix account under which your own
workspace runs; by default the user behind `sudo`) additionally sets up the
**fleet agent**: a service that runs as root and listens on a Unix socket that
only the named user can open. Your workspace then gets
**`Settings → Installations`** (it needs the enterprise `admin` feature). The
available actions are to create an installation, edit who may sign in, suspend,
resume or delete one, upgrade everything at once, and view every installation's
spending for the month. Every action goes through the
agent's audit log at `/var/log/zynai/fleet.jsonl`.

`https://acme.example.com` is up by the time `create` returns, and the first admin signs
in with an emailed code. `ZYNAI_LICENSE_KEY` in the environment (or
`--license-key` followed by `)` is carried into every workspace, so that a partner's white-label key covers all of them.
Not root? Each command prints exactly what to run as root, while `--dry-run` only displays it.

## Signing the engines in without a terminal

Hosted servers sign in the engine CLIs under **Settings → AI → Providers**:

- **Codex**: the button `Connect ChatGPT` shows a one-time code to type on
  OpenAI's device page. After it connects, Settings shows the account and has
  **Manage account or sign out**, then **Sign out**, which lets someone else link
  their own.
- **Claude Code**: the in-app sign-in opens Anthropic's sign-in page in your
  browser. Once you log in, it displays a code that you paste into the field
  `Paste the code from Claude` and confirm with `Finish sign-in`. The server hands
  the code once to the unmodified `claude` CLI and does not keep it. The login
  ends up where Claude Code normally stores it, tied to the account that runs
  your bots. Anthropic allows this particular sign-in for a hosted, unmodified
  Claude Code on your own subscription, so the bots draw on that subscription's
  usage limits. After signing in, `Manage account or sign out` then `Sign out`
  runs `claude auth logout` against that account's configuration directory and
  verifies with `claude auth status`, which frees the slot for another person to
  sign in with their own plan. Halt any running Claude tasks before changing
  accounts, since a sign-out leaves running tasks untouched.

## Using it from your computer

One pairing is enough. Afterwards any browser, from any machine that can reach
the server, can use it. On the server, run one of these:

```sh
npx zynai pair                         # npm install
pnpm zynai pair                                # from a checkout
docker compose exec zynai zynai pair     # Docker
```

It prints a 12-character pairing code (single use, valid for 10 minutes, or for
up to 24 hours with `--ttl 24h`) plus the link that carries the code. The link
is composed from the address used to reach the server (`--public-url`, `--domain`, `--tunnel`,
`--tailscale`, `--lan`, or `ZYNAI_PUBLIC_URL`). Open the link, or open `/pair`
on that address and type the code. After pairing, the browser holds a session
cookie that is valid for 30 days, extended on use, with a 180-day ceiling, and
revocable from the devices list. The cookie is saved and the app
loads. `npx zynai devices` lists the paired devices and
`devices revoke ID` signs one out.

In the desktop app, pick `＋ → Connect to another computer` and paste the
link. You can also type the address (`zynai.example.com`,
`192.168.1.20:8799`, a `*.ts.net` name) and the pairing code, each in a separate
field. The sheet probes the address and reports what it found, for example
`✓ hetzner-1 · Zyn AI 0.1.215 · HTTPS`. A bare address is tried over https
first, then over plain http when it is a private address. Unencrypted http is
accepted just on a private network (LAN addresses, Tailscale's `100.64/10` range
and `*.ts.net` names, `*.local`). A public http address is refused, with advice
on what to do instead.
Generate a fresh code for each device: `npx zynai pair --label "My
desktop"` gives full access, while `--phone` restricts the code to chat and
approvals. Each code serves one device, so a code your phone has used will not
pair the desktop too.

**Connect to hetzner-1** loads the server's own page with the code filled in,
and the app stays signed in over restarts. The strip along the window's left side
lets you move between this computer and each server. Bots and chats do not move.
A link copied from elsewhere works too, through the `Server` menu entry
`Add Server from Copied Pairing Link…` (hold Alt on Windows or Linux to make the
menu bar appear).

**Let your server use this computer.** This is available on Windows x64, macOS 13
and later, and Linux desktops running Xorg. When the desktop is paired with a
full-access code (the server's owner), it shows one switch,
`Let {name}’s bots use this computer`. With it on, the server's bots can see and
operate apps on this computer's screen and use the MCP servers you keep for it,
for as long as the app is running. The switch lives in the add form
(`Connect to another computer`), on the row for the server under
`Settings → This app → Your computers`, on its card under `Settings → Devices`,
and in the Screen panel of the server's own page, which prompts one more time in
a native window since the server serves that page. On a Mac the first use brings
macOS prompts for Accessibility and Screen Recording. On Windows nothing further
is required. Folders and the terminal are part of the same offer, and you control
them with
**Pick what it can use**; the switch turns it off at once, and the menu bar's
or the tray's Zyn AI item pauses it, as it does your Clouds. See
`apps/docs/content/docs/computers/lend-to-your-server.mdx`.

Nothing needs switching on at the server: it accepts a computer only from its
owner's pairings, and a phone-scope code or someone else's pairing is never
offered it. Turn it off by setting `features.sharedComputers` to `false` in the
server's config, or set it to `true` to allow every paired session to lend its
computer. Nothing is shared before you switch it on. Under
`Settings → This app → Your computers → Computer access`, pick read-only folders
and, if you want, permit edits. A free-form terminal and screen or app control
each require their own opt-in, each confirmed in a native dialog. They can reach
information outside the chosen folders, so lend a computer only to a workspace
you trust, since its bots and AI providers may receive what is shared. File reads
are capped at `2 MiB` and writes at `256 KiB`. Transfers never follow links and
never delete files. Local screen control additionally needs operating-system
permissions and a supported desktop driver. The microphone is not part of it.

**Bots work together only within one place**: bots on this computer can't
reach bots on the server. Settings → Import & export carries a backup from one
to the other.

Suppose you ask a bot to reach a teammate that lives in another of your places
(another server, or this desktop). Instead of just failing, the bot names the
place where the teammate lives and says how to bring the two together. To make
that possible, the app tells each of your places the names, and only the names,
of the bots that live in your other places.

To move by hand, export a backup from the computer you are moving from, in
`Settings → Import & export`, with the button `Export a full backup`. Then, on
the server, open `Settings → Import & export` and use `Import backup`. Keys for
APIs, engine logins and paired devices all remain in place on both ends. Routines
and webhooks arrive paused.

Only conversations that a person starts themself on that server can use what is
shared. Bots, routines and webhooks of other people on that server cannot.
Credentials and login stores (`~/.ssh`, cloud CLIs, browser profiles, keychains)
and the internals of `.git` are out of reach of any shared folder. The desktop
logs every request, and you can see the log under `Computer access`.

Lending works only when this desktop is awake and the app is running, even while
a different workspace is on screen. `Stop sharing` revokes access. Quitting the
app halts the connector, though a command already dispatched to a local app can
still complete. `Forget` additionally ends sharing and logs this desktop out,
leaving the server's bots and conversations intact. Should the sign-out fail to
reach the server, the app shows a warning: revoke the session there once it is
reachable, or at once if the device is lost.

The server still binds loopback only and still treats programs on loopback as the
owner, but never a browser (a later section covers that). The second entrance is
a paired session: a bearer token or a cookie, same-origin only, carrying a scope.
The scope is `admin` by default, or the chat-only scope that `--phone` gives,
which may chat and approve but cannot alter settings or pair anyone else.

Five wrong codes inside five minutes from one address lock that
address out for five minutes ("Too many codes were wrong. You can try again at 11:19.").
Should your proxy fail to pass on the client's address, every visitor appears to
come from the server's own machine. Wrong codes then never lock any single person
out. Instead, after five wrong tries, all open codes stop working and a new code
must be made. With cleartext HTTP (`--lan`, or a LAN address lacking TLS), the
session cookie is not marked `Secure` and travels unencrypted, so for anything
beyond a private network you trust, prefer HTTPS (`--public-url` behind your
proxy, `--domain`, `--tailscale`).

Loopback means owner only when the request really originates on this machine. A
LAN client that sends the header `Host: 127.0.0.1` is still a stranger.

Native clients (the CLI, scripts) send the token as `Authorization: Bearer …`.
For the live event stream they first obtain a single-use ticket from
`POST /api/auth/stream-ticket`, valid for 5 minutes, and then open
`GET /api/events?ticket=…`. This is needed because `EventSource` cannot set
headers.

`GET /.well-known/zynai/environment` is open to everyone and describes the server to a client: a durable
`environmentId`, its label, its version and the capabilities. Saved connections
compare that id, so an address that was reused and now leads to another server
gets rejected with a clear error.

A server with no public address can still be reached through an SSH tunnel,
which is the remedy:

```sh
ssh you@your-server -L 8799:localhost:8799
# then run `zynai pair` on the server and open the "Browser on this machine" link it prints
```

One browser sign-in through the tunnel suffices, exactly like any browser on the
server's own machine.

### A browser signs in

Browsers are never given loopback trust, on any server. A request carrying the
`Sec-Fetch-Site` or `Sec-Fetch-Dest` header (every browser sends these toward a
loopback address and a page cannot strip them), or a WebSocket handshake that has
an `Origin`, requires a session. A web page is simply not the server owner, even
if it sits on this very computer. Programs are not affected: the CLI, scripts,
`curl` plus the companion send neither of those headers.

When you open the web UI for the first time, in a browser on the server's own
machine, it shows the sign-in page. With no way in, `zynai pair` prints
a link for it:

```
  Browser on this machine     http://127.0.0.1:8799/pair#code=XXXX-XXXX-XXXX
```

Open that link and choose `Connect` (or type the code into the sign-in page), and the browser
keeps its session cookie from then on. `zynai` (the guided start) prints
that link too when it launches the browser for you. The desktop app is
unaffected: the window attaches the app's own per-launch owner header to each
request and WebSocket sent to its server, while any other Electron session is
kept from reaching that server at all.

For development, `pnpm dev:server` sets `ZYNAI_DEV_TRUST_LOCAL_BROWSER=1`, so a
browser on Vite's dev page (`pnpm dev`) stays the owner. The server honours that
variable solely when run from source under owner trust, and logs a warning when
it does. It ignores it in a built server, the desktop app, hosted workspaces and
Zyn AI Cloud.
Run `ZYNAI_DEV_TRUST_LOCAL_BROWSER=0 pnpm dev:server` to try the sign-in.

### Loopback trust: owner or service

Each bot's shell runs on the server under one shared user, so each bot is also a
loopback caller. That is harmless on a single-person server, where the bots are
that person's. It is not harmless on a shared workspace: any user might tell a
bot to `curl` the local API and alter settings, keys, MCP servers or webhooks
with owner rights. So at start-up the server decides how far a session-less
loopback request is trusted, and logs the choice:

```
local requests: owner trust (self-hosted default)
local requests: service trust (hosted workspace); without a session, loopback may use only health, the Slack worker's guarded routes and bot capability routes
```

| Trust | Default for | A request from loopback without a session may |
|---|---|---|
| `owner` | a self-hosted server and the desktop app | do everything |
| `service` | a hosted workspace: any of `ZYNAI_ADMIN_URL`, `ZYNAI_ADMIN_WORKSPACE` or `ZYNAI_ADMIN_MEMBERSHIP` set (shared-workspace Full access only works there, so it is covered too) | read health, who-am-I, the bot list, a thread's messages and a bot's picture; open a thread; send through the guarded route; watch and stop its exact request; withdraw a queued line; **decline** a card; use the bots' own capability routes (`/api/internal/*`, which check their own per-turn token) |

Under `service`, every other request from loopback needs a real session and is
answered with a 403. That covers settings and keys (`/api/config`), instances,
MCP servers, webhooks, session and pairing management, people and sign-in lists,
usage figures, budgets, the decision log, fleet and workspace backups. It also
covers bot creation or loosening, and approving or answering any card. Only the
Slack worker is a session-less local caller of a hosted workspace; it needs
nothing further and carries on untouched. Real sessions (portal sign-in, email
sign-in, or pairing) behave the same under both trust levels, each with its own
scope.

Set `ZYNAI_LOOPBACK_TRUST=service` on a self-hosted server people share (with
an email sign-in list, say), or `ZYNAI_LOOPBACK_TRUST=owner` to opt a hosted
workspace back to owner trust, in which case the log warns. Every other value is
read as `service`. The desktop app disregards this setting, because its local
changes already depend on a per-launch capability of the app itself. Zyn AI
Cloud disregards it too and is fixed at `service` (see
[`docs/cloud-pro.md`](cloud-pro.md)).

With `service` on a self-hosted server:

- `zynai serve` in a terminal still prints the first pairing code. It
  gives the server it launches a one-time secret on the server's stdin (not
  through the environment, since every engine inherits that), and the secret
  unlocks the pairing route for just that CLI. `--no-pair` skips the code. If the
  server refuses a code anyway, `serve` says why and keeps running. With no
  terminal (a service), no code is printed and email sign-in is suggested
  instead.
- `zynai pair` and `zynai devices`, run later from another
  terminal, are rejected just as other admin changes are, and they tell you so.
  Pair from the server's Settings as a signed-in admin
  (`Settings → Devices → Add a device`), or let people sign
  in with their email (`zynai access add you@example.com`, which edits
  the sign-in list on disk).
- A browser opened over an SSH tunnel gets the sign-in page rather than the app.
- The MCP server script works with `ZYNAI_TOKEN` set to a paired session.

**`service` leaves one gap open.** On a shared workspace, a bot's shell is still
as capable as the Slack worker. By way of the guarded route, it can post into
the thread of any bot, including threads that already run at Full access (the
request field `expectedApprovalMode: "full"`). When shared Full access is
switched on, it can also start fresh Full-access threads. Either way the work
goes ahead at Full access with no approval card, so whoever is able to chat with
a bot can gain Full access through it. Stopping a request or declining a card is
possible too. Approving a card, editing settings, keys, people or sessions, and
loosening a bot's permissions all stay out of its reach. Closing the gap is
planned with a relay token held solely by the Slack worker; after that,
session-less loopback calls would get no answer from those routes. Until then,
turn on shared Full access only where every user may rightfully have Full
access. A bot's shell can also still read files owned by the server's user
(`config.json`, the engine's environment). Fixing that takes a second Unix user
for engines, which is its own piece of work.

## Sign in with your email

For a workspace that others use daily, signing in with a mailed code fits better
than a pairing code, which suits the owner's own devices. That means setting an
allow-list, and `/pair` on your server offers "Use email to sign in" first.

```sh
ZYNAI_SIGNIN_EMAILS="her@yourcompany.com, @yourcompany.com"   # full access
ZYNAI_SIGNIN_MEMBER_EMAILS="freelancer@example.com"          # chat and approvals only
```

Signed in as an admin? Settings → Remote access → **Who can use email
sign-in** edits the same list in the browser, no command line needed. With the
npm package, the same can be done from the command line, whether the server is
running or not, with no restart needed:

```sh
npx zynai access add her@yourcompany.com
npx zynai access add freelancer@example.com --chat-only
npx zynai access list
```

An entry is an email address or a `@domain` (everyone at that domain). Admins get
the same access as a pairing code from `zynai serve`; users get the
chat-only scope, the same as `zynai pair --phone`. The same lists live
in `config.json`, under `signIn.admins` and `signIn.members`, and the settings
API can change them with no restart. A variable that names someone outranks the
matching list, which is how a container or service unit gets its first admins.
While that holds, Settings declines to edit the list and tells you which variable
to change. If the variable is left blank (as `.env.example` and the Compose files
ship it), the list belongs to Settings.

The code itself is meant to come from the Zyn AI account service. That
service is not running, so an emailed code needs your own mail server (set up
below); pairing codes work without one. With the account service, your server
needs no email credentials: it asks
the account service to send the code, the server checks the answer, and issues a
session cookie of its own. The browser speaks only to your server, and only the
allow-list decides who is welcome. Wrong codes count toward a separate lockout:
ten within one minute from a single address suspend sign-in from that address for
a minute. Sessions made through a sign-in show the email in
`zynai devices` and can be revoked the same way.

To route the codes through your own mail server, which avoids the account service
so that no Zyn AI account is created, hand the server an SMTP address:

```sh
ZYNAI_SIGNIN_SMTP_URL="smtps://signin%40yourcompany.com:PASSWORD@smtp.yourcompany.com:465"
ZYNAI_SIGNIN_SMTP_FROM="Zyn AI <signin@yourcompany.com>"   # else the user name, if it is an address
```

`smtps://` means TLS from the first byte (port 465). `smtp://` negotiates
STARTTLS (port 587) and rejects a server that is unable to, except when the mail
server sits on this machine (`smtp://localhost:25`). The user name and password
must be URL-encoded (`@` is `%40`). The server itself generates every code: 8
digits, usable once, valid ten minutes with five attempts, held only as an
in-memory hash (a restart voids pending ones), and at most one new code every 30
seconds per address. The allow-list, lockout and sessions work as described
above. Store the URL in the service's environment file, not on a command line.

### Inviting people

`Settings → People` shows everyone allowed to sign in, with role, last-seen time
and each person's spend for the current month. The button `Invite` adds an
address (or `@company.com` to cover everybody there) and displays a link of the
form `https://your.host/pair?email=name%40company.com`, which leads to the
sign-in page with the address pre-filled. The single-use code is still mailed to
that address. A role changes in one click, and deleting a person blocks further
sign-ins.

On a hosted server whose members your organization's Admin manages
(`ZYNAI_ADMIN_MEMBERSHIP=portal`), this list decides nothing, so Settings →
People shows, read-only, who has signed in and what they spent, with an
**Open Admin to manage people** link to that workspace in Admin → People. Remote
access page lists the signed-in devices there, with no way to create pairing
codes (a hosted workspace turns them down).

### Company sign-in

People can sign in with their Google Workspace, Microsoft Entra ID or Okta
account, or any other OpenID Connect provider. It works on every self-hosted
server that is run as a server (not one the desktop app runs), without a
licence, and needs the server to have an https address of its own.

1. Open **Settings → People → Company sign-in → Set up** and pick the provider.
2. Copy the **Redirect address to register**
   (`https://your.host/api/auth/company/callback`) into an app you make at the
   provider, as below.
3. Enter what the provider gives you and the email domains that may sign in.
   **Check settings** asks the provider without saving anything.
4. Save, then turn on **Sign in with <company>**. `/pair` now offers "Continue
   with <company>".

**Google Workspace.** In the Google Cloud console, open Google Auth Platform,
set the audience to Internal, and create a client of the type Web application
with the redirect address. Enter its client ID and secret. The domains must
include your Workspace's primary domain, not only an alias.

**Microsoft Entra ID.** Under App registrations, register an app for this
directory only, with the redirect address as a Web platform. Enter the
Application (client) ID, the Directory (tenant) ID and a client secret made
under Certificates & secrets. The secret expires; put a new one in with
**Edit** before it does.

**Okta.** Create an app integration with OIDC and Web Application, add the
redirect address as a sign-in redirect, and assign people to it. The issuer
address is your Okta address, such as `https://yourcompany.okta.com`, or that
of a custom authorization server, without a slash at the end.

**Other.** Enter the issuer address exactly as the provider publishes it in
`/.well-known/openid-configuration`. The provider must support the
authorization code flow with PKCE (S256), a client secret, and ID tokens
signed with RS256, PS256 or ES256.

#### Who gets in

- The address must be verified. For Google that is `email_verified` in a
  Workspace account; for Okta and others `email_verified`. Entra sends no such
  claim, so its sign-in name (`preferred_username`) is used, whose domain your
  directory has proved. A guest's sign-in name comes from elsewhere and is not
  used. Entra's `email` is used only when you add the optional `xms_edov` claim
  and it says the domain is verified.
- The address must be at one of your domains, or be on the sign-in list
  already. With Entra it must always be at one of your domains.
- **New people at these domains** either join as users, or must be on the
  sign-in list or in the staff directory first.
- It never makes anyone an admin. An admin signs in with an email code or a
  pairing code once, then chooses **Link my company account**; from then on the
  company account opens their admin access. Without that link, a company
  account with an admin's address is refused.
- After the first sign-in a person is known by their company account, not
  their address. Someone new who is given an old address is refused until an
  admin chooses **Unlink account**, also when the directory deleted the old
  person and added the new one. Unlinking hands them the old person's chats and
  files, which belong to the address.

**Require it for users** refuses emailed codes to everyone but admins. Pairing
codes keep working, and people who are signed in stay signed in until their
session ends. Turning company sign-in off signs out people who can only get in
that way. **Block** ends one person's access now: their browsers, open
streams, the script keys they made, and the devices paired from their signed-in
browser. Their bots, chats and files stay. A code an admin made for someone's
phone does not say whose phone it is: end that one under **Remote access**, or
let people sign in from the phone's browser instead.

The desktop app keeps its windows on servers it knows, so there people connect
with a pairing code instead.

#### Staff directory (SCIM)

A staff directory can add people and end their access by itself. Create a
**Directory token** under Company sign-in and give the directory the **SCIM
address** (`https://your.host/scim/v2`) and that token. The token is shown
once and kept only as a hash. Replacing or revoking it works at once.

- **Entra:** under Enterprise applications, create an application that is not
  in the gallery, open Provisioning, choose Automatic, and enter the address
  as Tenant URL and the token as Secret Token. Assign people, then start
  provisioning. Turn group provisioning off.
- **Okta:** in an app integration with SCIM provisioning, set the base URL to
  the SCIM address, the unique identifier to `userName`, the authentication
  mode to HTTP Header and the token as its bearer token. Turn on creating,
  updating and deactivating users, and leave groups off.
- **Google Workspace** has no SCIM connection for apps you add yourself. Use
  **Block** in Settings, or suspend the account and block it here.

Someone the directory adds may sign in as a user. Someone it deactivates or
deletes is refused, and everything they had open ends at once, as with Block;
nothing of theirs is deleted, and activating them again lets them back in.
**Allow** lets back in someone the directory deleted, or turned off before you
revoked its token. A person who was here before is matched by an address at one of your domains.
The directory cannot see or change anyone else, never an admin, and cannot
lift a block an admin made. Groups are not supported and answer 501.

#### What is kept, and what the server connects to

Settings, linked accounts and the directory's people are in
`<data dir>/company-sign-in.json`, readable only by the server's user. It holds
the client secret, as `config.json` holds provider keys, and is part of full
workspace backups: restoring an older backup brings back who was blocked then,
so check the list afterwards. While the file cannot be read, only admins can
sign in by email.

The server connects only to the issuer you enter and the addresses it
publishes, over https, without following redirects. Google, Entra and Okta must
be on the public internet. **Other** may be on your own network, because an
admin of this server chose it, but it can never name an address more private
than its own, and cloud metadata and link-local addresses are always refused.
Plain http is accepted only for a provider on this same machine.

### Who may answer a card

The approval cards come from the AI provider itself (see the approval modes). Zig
Bot invents none. Where several people share a workspace (portal membership, or
an email sign-in list naming users), Zyn AI restricts only whose answer is
accepted, and only if the card is traceable to a person:

- Cards belonging to a request a user sent, or sitting in a thread a user opened,
  are answered by that user. Admins and the owner can answer any card.
- A thread a bot started while serving somebody's request (work handed to a
  teammate with `coordinate_bots`) traces back to that somebody, so the cards
  from that work are theirs as well.
- A card tied to nobody (created by the owner at this machine, by a routine or
  webhook, through Slack, or in a thread older than this tracking) may be
  answered by any user.
- Under `service` trust, a local caller with no session may only decline.

In a one-person workspace, whoever can chat may answer. Every answered card
stores the answerer (`card.answeredBy`), and so does its decision-log row. For
each thread, the person it was opened for sits in a file private to the server
(`<data dir>/thread-starters.json`). Clients never receive it.

### Who can see a bot

Where several people share a workspace, an admin can restrict a bot's audience:
**Bot settings → Who sees it** (in the browser, for admins), or when
creating it. `New bot` has the same choice, and both `POST /api/bots` and
`POST /api/teams/import?visibility=…` accept it, so a bot meant for a sensitive
job never appears to everybody first. Over the API the field is `visibility`:

- `"everyone"`: all signed-in people. This is the default.
- `"admins"`: admin sessions only.
- `{ "people": ["ada@company.com", "@hr.company.com"] }`: the addresses and
  `@domain` entries named, plus admins.

Think of it as access control rather than an approval step: it takes effect
immediately. When a user
lacks permission, neither the bot nor its threads can be reached. All of their
content, from attachments, runs, routines and sends to approval cards,
reactions, exports, pictures and messages, gets the same 404 an unknown id
would. The bot is hidden as well from the live event stream, the team map,
webhooks, routines, search and the bot list. However a bot reaches a user, its
audience list is stripped, as are the ids of any teammates that user may not
see. When an admin
changes who may see a bot, every open app re-syncs at once and shows only what
its person may see now. Someone who was offline catches up the same way when
they resume from where they stopped. The apps of admins are not touched.

- **Rooms.** Every room has a single transcript shared by everyone in it, which
  means all its bots need the same audience. Admins too are told no, in plain
  words, when they try to create a room, add a bot, or schedule a call between
  bots with different audiences. A bot already in a room can be restricted; the
  room then narrows to those people who can see every one of its bots. Each room
  also keeps its narrowest-ever audience as its floor. Taking out the restricted
  bot, deleting it or widening it therefore never exposes the transcript to
  anyone new. Opening a room takes two things: sight of all its bots and a place
  within the floor. Such a room is kept out of recall, the recent-work brief and
  the daily memory log of every bot with a wider audience, and those bots cannot
  save notes from it into memory. The upshot is that nothing a restricted bot
  said in the room can resurface through a bot that everybody can see. To widen a room, an
  admin says so explicitly: **Bot settings → Who sees it** lists the
  rooms that fewer people can see than can see the bot. Each offers a button that
  opens the room to everyone its bots permit (the app label is
  `Open {room} to everyone its bots permit`; the underlying call is
  `PATCH /api/groups/:id` with `{"resetAudience": true}`). That resets the floor
  to whatever the room's present bots permit, and the admin activity log records
  it.
- **Departments.** A user sees a department only if they can see a bot or room
  inside it.
- **Bots working together.** A teammate in any department can be reached
  (`coordinate_bots`, the roster plus `list_bots`, @mentions, a Chief's team), but
  only when precisely the same people see both bots. Otherwise one bot's thread
  might carry the other's answers to people who must not see them. A bot that
  nobody restricted has "everyone" as its audience, so behaviour stays as it is
  until an admin restricts one. A bot created by a Chief (directly or via a
  reviewed team setup) inherits the Chief's exact audience and a copy of its
  connected apps.
- **Who sees everything.** The people and services that see every bot are admin
  sessions, the owner at this machine, and the session-less local service (that
  is, the Slack worker running under `service` trust). A device paired by code,
  with no email, sees only the bots visible to everyone. A bot's audience list is
  never sent to users.
- **Files.** A file is refused only if every item that uses it (a thread message,
  a bot's picture) is hidden from the person asking. One not used anywhere yet (a
  person's own fresh upload) is served, and its name is random.
- **Not covered.** Text already pasted into a conversation that the user can see
  stays (an earlier hand-off, a hand-copied message, or notes a bot saved to its
  own memory files while it sat in a room with a restricted bot). A bot's shell
  can still read server files, as always. Slack is governed in your
  organization's Admin: anyone permitted to message a bot's Slack app gets that
  bot through Slack.

The desktop app lacks chat-only user sessions and omits this setting, so nothing
changes there.

On the Workspaces screen, creating a workspace for a client presents a similar
link for the admin of that workspace, so each client gets a single address,
workspace and link.

## Announcements from the project

When the app opens, the server pulls the project's public announcements file from
the public releases repository on GitHub (host `raw.githubusercontent.com`,
repository `Ayyappan9115/zyn-ai-releases`). It is refreshed at most hourly by an
anonymous plain GET that carries nothing of yours. The pages may then show a card
in a corner (product news, a tip, or an offer from a sponsor), once per person
([docs/announcements.md](announcements.md)). Set `ZYNAI_DISABLE_ANNOUNCEMENTS=1` in the server's environment to never
download it and never display such cards.

## Attachment storage

Attachments from people, plus pictures a bot displays inline, are stored in the
`attachments` folder inside the data directory. Nothing in it is ever deleted,
because earlier messages keep referring to it, so the server stops accepting new
files when the folder reaches 512 MB. A team hits that faster, so set
`ZYNAI_ATTACHMENTS_MAX_BYTES` in the server's environment and restart, for
example `ZYNAI_ATTACHMENTS_MAX_BYTES=4294967296` for 4 GB.

Any single file may reach 100 MB, whether a person uploads it or a bot attaches
it, and the setting above does not alter that limit. The figure equals
Cloudflare's upload ceiling, so tunnels carry it as well. Video or audio above
25 MB will not play inline in the chat, but it still downloads. A linked file
from a bot downloads at sizes of 500 MB too.

## Putting a proxy in front

A reverse proxy of any kind will do, as long as you take care of these:

1. **Forward the real `Host`**, and set `X-Forwarded-Proto` too. Requests
carrying forwarding headers count as remote and need a session. A proxy
therefore gains nothing by rewriting `Host` to `127.0.0.1`, or by relaying a
stranger's `Host: localhost`. Whether the session cookie is `Secure` follows the scheme
   the proxy reports, which also feeds the same-origin check.
2. **Set `X-Forwarded-For` on your own** (Caddy and nginx already do) and discard
   any copy the client sent, since the pairing lockout tallies failures per first
   forwarded address.
3. **Never buffer** the event stream: in Caddy use `flush_interval -1`, in nginx
   `proxy_buffering off`, since the UI receives events over SSE.

Then start the server with `serve --public-url https://your.domain` (or set
`ZYNAI_PUBLIC_URL=https://your.domain`) so pairing links, and
`ZYNAI_WEBHOOK_PUBLIC_URL=https://your.domain` so hook URLs, are printed with
the public address. `serve` checks that the address replies as this very server,
and reports that on its Reach line. The file [`deploy/Caddyfile`](../deploy/Caddyfile)
serves as the model setup.

## Opening a desktop from another device

Inside a paired admin browser, just like in the desktop app, `Take control`
switches the Computer panel's image into a live desktop. It works for private
desktops (config section `localVm`) and for your own VPS (a cloud desktop),
through the same address as Zyn AI. `Full screen` enlarges the viewer, using the
same session. Shared, per-bot or pooled private desktops attach through the
loopback port of their managed container. Desktops on a VPS attach through an SSH
tunnel that the server opens. Neither needs an extra public port or a
viewer-origin setting. Keep private-desktop VNC ports loopback-only and the ones
on a VPS private.

The app's reverse proxy needs WebSocket upgrade support, must keep `Host` intact,
and must set `X-Forwarded-Proto` to what the browser sees. The same holds with
Tailscale Serve. Viewer calls demand an admin session, and signing out or
revoking it shuts any open viewer. Chat-only pairing grants no desktop control.

When idle, managed VPS desktops switch off after 480 minutes unless changed. The
knob is `vpsIdle.timeoutMinutes` in `config.json`, an integer between 5 and 1440.
Private desktops use a separate setting, `localVm.idleTimeoutMinutes`. Under
`localVm.mode: "per-bot"`, giving a bot `localVm.keepDesktopRunning: true` keeps
its desktop alive through idling. It still counts toward `localVm.maxInstances`,
and deleting the bot clears the flag.

While a private-desktop viewer is open, that desktop's idle timer stays active.
Remote VPS viewers share one tunnel, which shuts 30 seconds after the final
viewer leaves, allowing
reconnects during that interval. **Give control back**, closing the panel or
navigating away from the page returns the computer to the bot.

`Keyboard` sends text from a phone, and `Clipboard` exchanges text with the
desktop, with edits to the clipboard synced on their own. The desktop scales to
the window, and fullscreen is offered if the browser supports it. A hosted Cloud
keeps the viewer its provider issues in a window or tab of its own.

Those controls belong to the web app. The native phone apps bring computer
viewers of their own, so use a paired browser for interactive private-desktop or
VPS access. The [viewer verification recipe](verification/desktop-viewer.md)
covers the proxy-boundary notes and the offline regression checks.

## Using it from your phone

**An admin on a hosted server, signed in by pairing code or by email?**
`Settings → Devices → Add a device` produces a single-use code and QR right in
the browser, and lists all paired devices with a sign-out button. No command
line involved.

Pairing the iOS app mirrors pairing a laptop: scan the QR
code that `zynai serve` (or `zynai pair`) prints, paste the
whole link `https://host/pair#code=…` into the pairing screen's address field, or
enter the address first and the code after. Either way the phone gets a session of
its own, listed and revocable with `zynai devices`. What it may do is
the code's scope: a code from `zynai pair` carries `admin` and the app
shows everything; a code from `zynai pair --phone` (also what the
guided phone setup issues) permits chat, approvals and reading. The app hides bot
and section creation, model changes, avatar generation, app connections and cloud
desktops, which remain the owner's. Reinstalling a server at the same address
gives it a new identity, so the app asks to pair again instead of presenting the
old session to it.

Both native apps pair this way. `zynai pair --phone android` prints the
QR using the app scheme, which Android's scanner requires; iOS accepts either
that QR or the web link, for example `docker compose exec zynai zynai
pair --phone android --public-url https://your-domain`. `pair` is never
interactive, so scripts can run it just the same. There is nothing more to
install, and the phone ends up as an ordinary session.

An older way is still supported, and worthwhile only on a LAN or tailnet: start
the companion sidecar beside the server, then pair using its own QR. It announces
itself on your private networks (Tailscale-aware) and mints its own per-device
credentials, which are **not** `zynai devices` and are revoked from
a page of its own, at the link it prints (`127.0.0.1:8811/#token=…`). The
companion also talks to phones over plain HTTP on port 8810, so do not run it on
a public server. Only a git checkout contains it: the Docker image and the npm
package both omit it.

```sh
node --experimental-strip-types companion/src/index.ts
```

## Usage and costs

At the end of every turn, one line is appended to `<data
dir>/usage/YYYY-MM.jsonl`, holding bot, model
and engine, input and output tokens, the cost the engine reported (genuine with a
metered key, a comparable figure under a subscription, missing if the engine
reports none), and who asked, which is the email someone signed in with,
otherwise the device label, a routine, another bot or this computer. Message
text is never stored. The History view in `Settings → Spending` spans a chosen
time range and splits by engine, day, person, model or bot, while `Export CSV`
gives one line per turn. Owners can fetch the same data from the API:

```sh
curl --header "Authorization: Bearer $TOKEN" \
  "https://zynai.example.com/api/usage?from=2026-09-01&to=2026-09-30&groupBy=user"
curl -o usage.csv -H "Authorization: Bearer $TOKEN" \
  "https://zynai.example.com/api/usage.csv?from=2026-09-01&to=2026-09-30"
```

The dates are inclusive, in UTC, and no more than a year apart. If omitted, the
range is the current month so far.

### Usage caps

Out of the box, no limit applies to bot usage. The owner may set daily and
monthly caps, server-wide and per bot, in estimated dollars and in tokens,
through `Settings → Spending → Usage caps`, in `config.json`, or, for the
server's own caps only, from the environment
(`ZYNAI_USAGE_CAP_DAILY_USD`, `ZYNAI_USAGE_CAP_MONTHLY_USD`,
`ZYNAI_USAGE_CAP_DAILY_TOKENS`, `ZYNAI_USAGE_CAP_MONTHLY_TOKENS`,
`ZYNAI_USAGE_CAP_STOPS`). A reached cap stops new unattended work (routines,
webhooks, app events, Bot API calls, and hand-offs with nobody waiting) until the
day or month turns over. Nothing is cut off mid-turn. Each setting, along with
what people experience, is covered on the [Usage caps](usage-caps.md) page.

### When an engine runs out

A turn that ends on a usage limit (the 5-hour or weekly limit of a subscription,
the weekly window of a single model, or the extra usage credits of a model) has
two outcomes. In the first, the person chose a backup that can take over: the bot
carries on by itself on it until the limit resets, and the person gets a
notification once per limit stretch, shaped
`{engine} reached its limit until {time}, so {bot} is using {backup} meanwhile.`
(for example Codex, 14:00, Kai, Claude). In the second, there is no such backup:
no other AI is picked and the turn stops. If the setting
`Continue by itself when the limit resets` (`Settings → AI`, backup-model
section) is on, the notice says the bot will continue by itself at the reset
time. If it is off, the notice says the bot stopped and tells the person to open
the chat and choose the resume-at-that-time action, or to ask the bot to continue
once the limit resets. Nobody is asked to choose an AI. The details:

- **Which AI.** Backups chosen for the bot come first, then those in Automatic
  recovery. For a single model's own limit or credits, the same AI's default model
  follows them. To be eligible, an AI must be able to run a turn at this very
  moment (installed, signed in, permitted by your organisation, and not itself
  limited), must have the tools and working folder the current AI has, and must be
  reachable without asking at the conversation's approval level (an AI offering
  Auto-accept edits keeps it). Another sign-in of the same subscription is
  excluded, because it would rotate accounts around the provider's cap. A
  pay-per-use API key for the same AI qualifies, whether it serves as the backup
  or is the one that ran out; in the latter case a spend cap on the key can
  route the work to a subscription sign-in.
- **What moves.** What was sent when the limit hit is repeated on the backup, in
  that conversation only. The bot's configured model and its remaining
  conversations do not change. While the limit lasts, each new turn and conversation of every
  bot using the limited AI (from a person, a routine or a webhook) goes straight
  to the backup without trying the limited one, and a routine run stopped by the
  limit restarts there.
- **How long.** The AI that ran out is parked until the reset time it announced,
  or for one hour when it announced none or a time already past. The first turn
  after that hour tests it again. A single model's limit holds only that model,
  for at most six hours before a retry. Holds are written to `limit-holds.json`
  and `limit-takeover-holds.json`, so they survive a restart, an update or a
  stop-and-sleep of a hosted machine. A moved conversation returns when its AI's
  limit has reset, along with one line announcing it.

Some engines (the `omp` engine in ACP mode, with a
`429 {"type":"error",…} retry-after-ms=…` message) deliver the provider's raw
error as the whole reply instead of failing the turn. Zyn AI treats that as a
failed turn, not a reply, and shows the person plain words. It counts as a usage
limit if its wording says so, or if it is a 429 whose wait exceeds two minutes
(the AI is then held until the wait ends). A shorter wait means a rate limit and
a later retry. A reply that merely quotes such an error amid other text remains
a reply.

This is on by default. Start the server with `ZYNAI_QUOTA_SWITCH=0` to switch it
off. In that mode only backups named under Automatic recovery take over, and the
notification states that the bot waits. Every other value (or no value) keeps the
switch on. There is no equivalent entry in `config.json`.

### When an engine is signed out

A turn that stops because its AI has been signed out (an expired or revoked
sign-in) is announced once, inside that conversation and as a notification
shaped
`{engine} is signed out {where}. Sign in again in Settings → AI to keep using it.`
A button opens those settings. Refused turns afterwards still show as failed but
carry no second notice, and the Chief receives one incident, not one per turn. A
depleted-credit account, which some engines also stop on, is not a sign-out.

Backup AIs set on the bot itself, otherwise the app-wide backup whenever
Automatic recovery is switched on, continue the work meanwhile. The usage-limit
rules apply, with one exception: another sign-in of the same AI is acceptable
here, since nothing rotates around a cap. The person's message is resent there,
new turns and conversations begin there, and a moved conversation returns after
the AI is signed in anew from the app, or once a turn on it succeeds. Nothing is
chosen on its own for a sign-out, so without such a backup nothing moves. A new
turn retries the signed-out AI one hour after the latest refusal, unless its
status shows that it is still not signed in.

### Which engine a new bot uses

A saved default model (Settings, `zynai setup`, or the New Bot
defaults) always takes priority. Without one, a new bot receives the first engine
able to run, ranked: a Claude account first, then a ChatGPT plan, then Gemini,
then Grok (Grok Build, or an xAI key), and after those everything else, in the
order of `instances`. OpenCode comes last when it offers only its free models
that need no login.

At start the server chooses immediately. Afterwards it pings each of the person's
own engines with one small test message (the text `Reply with the single word OK`,
with 90 seconds of patience), best first, stopping at the first reply. A single
failure does not shift the default: that engine is retried 2 minutes later. Two
consecutive failures switch the default to the best engine that did answer, and
the failed one is retried after 10 minutes, then hourly. An engine that has
already answered (say, during the welcome check) may take the default after only
one failure. Organization models and the trial credit are left out of testing.
Results are stored for a day per engine and sign-in at
`<data dir>/providers/ai-checks.json`, so restarts do not repeat the test. On a
later start, while engines are still being read one by one, nothing is tested or
moved until that reading finishes, and a status remembered from the previous run
is never used for it.

The first bot the app created tracks the default, up to the moment someone
messages it or selects a model for it or for any of its conversations. Moves only
follow a test outcome: toward an engine that replied, away from one whose latest
test failed or is signed out or disabled, or upward to a better engine. A status
check that timed out leaves everything as it is, and no other bot is ever moved. To stop the
background test messages, start the server with `ZYNAI_AI_CHECKS=0`.

### The decision log

Each approval decision (a rule letting a tool call pass, a card displayed, or a
person's reply, together with its author: the session's email or device label;
`loopback` stands for the owner and `worker` for a local service that has no
session) is appended to `<data dir>/decisions/YYYY-MM.ndjson` (file mode 0600,
credentials redacted). Monthly files are kept for 180 days by default. Adjust
that with `decisions.retentionDays` in `config.json` (or through
`PUT /api/config`),
or `ZYNAI_DECISION_RETENTION_DAYS`, to keep them longer or shorter (1–3650
days; the environment wins). A month file goes only when the whole month is past
the window. A `decisions.ndjson` file and its `.1` sibling from an older server
remain readable and expire the same way. Admins can query it:

```sh
curl -H "Authorization: Bearer $TOKEN" "https://zynai.example.com/api/decisions?limit=200"
curl -o decisions.csv -H "Authorization: Bearer $TOKEN" \
  "https://zynai.example.com/api/decisions.csv?from=2026-09-01&to=2026-09-30"
```

The CSV has one line per decision, with the columns `time`, `decision`, `source`,
`bot`, `tool`, `summary`, `rule`, `unattended`, `answered by`, `thread` and
`request`. Any cell that would start a spreadsheet formula is prefixed with `'`.

### The safety floor

Full access settles all permission requests of a bot, and a saved command settles
one. The safety floor is a brief never-list that neither is allowed to settle. It
lists recursively deleting the filesystem root, the home directory or a top-level
system directory (examples `rm -rf /`, `rm -rf ~`, `rm -rf /etc`), and wiping or
formatting a disk (`mkfs` on a device, `diskutil eraseDisk`, `dd of=/dev/sda`, a
redirect to a disk device), plus fork bombs. Creating a filesystem inside a disk
image file or a loop device is excluded and is not listed.

The default is off. Turn it on by setting `safetyFloor.enabled` to `true` in
`config.json` (or via `PUT /api/config`), or start the server with
`ZYNAI_SAFETY_FLOOR=1`, which turns it on whatever the file says.
`GET /api/config` reports whether it applies as `safetyFloor.enabled`.

**Windows servers do not apply it yet.** On Windows the setting is accepted yet
has no effect. Nothing is inspected, refused or held back, and approvals work as
if it were off. A single start-up log line beginning `[safety-floor]` reports it (`The safety floor is switched on, but it is not applied on a Windows server yet: no command is checked.`),
and `GET /api/config` shows `safetyFloor.enabled: false`. To tell cmd,
PowerShell and Git Bash apart, the server would have to know which shell each
request targets, and for now it does not.

With the floor on, macOS and Linux refuse a listed command even when a grant
would have allowed it. Two things then happen: the bot receives the reason, and
`Blocked by the safety floor: …` appears in the conversation. The decision log
gains a row marked `auto-denied`, with the source `safety-floor`. A card you answer in person is
never overridden: with "Ask for approval" selected, the request is routed to you
as before, and whatever you Allow stays allowed.

The same holds for a command the floor cannot parse, such as one with an
unclosed quote or heredoc, or one over 32 KB: nothing approves it automatically. Such a command comes to you as a card, and the server log records that once,
without the command itself. At Full access, a bot on an API key cannot present a
card at all, so its call is simply refused.

Commands are parsed the way a POSIX shell would. Windows cmd commands (`rd /s
/q`, `format C:`) are not evaluated, because Mac and Linux hosts never run them.
A server on such a host that drives a Windows machine is therefore unprotected
for the work done there. PowerShell is covered, because PowerShell 7 also exists
for macOS and Linux: the text after
`pwsh -c` or `powershell -Command` is read both as POSIX and as PowerShell, so
`pwsh -c 'rm -rf /'` and `pwsh -c 'Remove-Item -Recurse -Force $HOME'` both get
blocked.

Only paths on which the engine consults the server first are covered. Models on
API keys (the chat runtime) get full coverage, whether at Full access or under
"Always allow this session". The same goes for each shell request from
Claude Code, Codex, Muse Code or any ACP agent. It makes no difference if
approval would have come from a stored command, a session allow that was kept,
or Full access. The engine's command line accompanies the request, so the floor
can read it even if the working directory is not known. Engines that run in
their own no-ask mode make no request whatsoever, so their commands never come
before the floor. At Full access, that describes Claude
Code (`bypassPermissions`), Codex with approvals off, and ACP agents in yolo
mode. Think of it as a safety net under saved commands and bots on API keys, and
never as a sandbox.

### Admin activity

For a workspace shared by several people (a hosted workspace; an email sign-in
list naming several people or an entire `@domain`; or a chat-only device, paired
or via a still-open pairing code), each admin change is logged next to the
decision log in `<data dir>/admin-activity/YYYY-MM.ndjson` (0600), kept for the
same window (`decisions.retentionDays` / `ZYNAI_DECISION_RETENTION_DAYS`; a
an idle server prunes on a schedule, and queued rows are flushed at shutdown).
The recorded changes are bot visibility, spend caps and prices, MCP servers,
webhooks, engines and API keys, pairing codes and revoked sessions, sign-in lists
and people, changed settings (naming the keys), and bots that were created,
deleted or had permissions changed. Each row names what changed and who acted,
which is the session's email or device label, or `This
computer` for the owner, `Command line` for `zynai` commands such as
`zynai access add` — and the values before and after. Values are
redacted. `[hidden]` replaces anything under a key naming a credential, all values
of a headers or environment map, the argument after a flag like `--api-key` or
`-k`, URL parameters like `?key=`, a token ahead of a URL's host
(`https://TOKEN@host`), and URL path segments that look like keys
(`/s/<key>/sse`). A key change therefore shows that the key changed, never the
key. A row covers only what its request named or saved, so two admins acting at
the same time each get credit for just their own change. The desktop app, and any
server used by one person, keep no such log.

`Settings → Data` (admins, in the browser; the section is Activity) presents
these rows alongside the cards that people answered, filterable by person, by
kind and by period, with CSV export. Over the API the same data is available:

```sh
curl -H "Authorization: Bearer $TOKEN" \
  "https://zynai.example.com/api/admin-activity?from=2026-09-01&to=2026-09-30&what=visibility"
curl -o activity.csv -H "Authorization: Bearer $TOKEN" \
  "https://zynai.example.com/api/admin-activity.csv?who=ada@company.com"
```

The query parameter `what` accepts `all` (admin changes plus answered cards; the
default), `approvals`, `decisions` (all decisions, including automatic ones), or
a single category among `config`, `people`, `session`, `webhook`, `mcp`, `engine`,
`bot`, `budget`, `visibility`. `who` does a partial match on name or email. Leave
out `from` and the list begins 30 days back. None of this reaches the cloud Admin
of your organization, which keeps an activity log of its own.

## Spend limits and sell prices (enterprise)

With the `budgets` entitlement, **Settings → Usage → Spend limit per month**
it caps the workspace: no bot begins a turn, whether a person, a routine, a peer
or a webhook triggers it, once the month's cost reaches the cap and until an admin
raises it. A warning appears at a configurable percentage. Admins receive one
in-app notification when the warning level is first crossed in a month and another
when the cap is reached (a new month or a new cap resets this).

The total covers every cost written to the usage ledger. Claude supplies
its own cost figure, real when your keys are used and an equivalent for personal
subscriptions. Tokens come back with no price from Codex,
OpenAI-compatible/OpenRouter, Grok, MiniMax and ACP engines. The server saves an
estimate for these and tags the row `costSource: "estimated"`. Prices come from a table built into
`server/model-prices.ts`: vendor list prices, with each entry recording where
and when it was read. Models missing from the table stay unpriced and out of the
total; the Spending page says how many turns that touched. All
estimates use the vendor's ordinary short-context rate; the real bill is higher
for long prompts, cache writes and priority tiers. For DeepSeek the estimate
takes the standard peak rate, and off-peak it is half of that. The DeepSeek
Harness (`dsh`) returns no usage figures in its ACP prompt result, so Zyn AI
takes per-call token counts, subagent calls included, from dsh's session logs. Pricing
uses the part of the model name after the provider, minus any trailing tag. A
price is assigned only to names listed on DeepSeek's own price page, which means
a model reached through any other provider, like Ollama Cloud or CommandCode,
belongs to that provider's billing and gets no price here.

With the `billing` entitlement, **Selling prices** takes your own price per
million tokens by model id, `driver/model`, or `default`. The History table and
the CSV export gain a `billable` column beside the provider's cost. When an
engine reports no cost, a price you assign to that exact model overrides the list
price in the estimate. `default` applies only to models missing from the list.
Both are ordinary settings in `config.json` (`budgets`, `billing`), also
reachable through `PUT /api/config`.

## A bot that also runs outside of the server

Certain engines come with a long-running entry point of their own (for example a
Hermes Agent gateway for Telegram, a Slack bot, or an OpenClaw session). Such a
process is the bot itself, running with its own workspace and memory, though it
was started outside the server. Being outside, it lacks the per-turn capabilities that the
peer-communication tools need, and it cannot hand work to teammates.

A standing capability comes from `external-runtimes.json` in the data directory,
which maps a bot id to a secret (32 characters or more) and to one existing
thread that the bot owns. Read the bot's id and the task `threadId` from the
local `GET /api/bots` answer. Choosing another thread in the sidebar does not
change the binding. Only peer communication is wired up this way, not the
filesystem or login setup of the external engine.

If the file does not exist yet, create it as shown; if it does, add your entry to
its JSON instead:

```sh
umask 077                        # keep the file private
BOT_ID=your-bot-id               # the bot that needs the capability
THREAD_ID=your-existing-thread-id   # one thread that bot owns
TOKEN=$(openssl rand -hex 32)    # a fresh secret
printf '{ "%s": {"token":"%s","threadId":"%s"} }\n' "$BOT_ID" "$TOKEN" "$THREAD_ID" > ~/.zynai/external-runtimes.json
chmod 600 ~/.zynai/external-runtimes.json
```

Keep the file private (`600` on Unix; restrict its Windows file permissions). A
Unix file that other users can access is ignored, with a warning. It is read on
demand, so adding, removing or rotating a token needs no restart, even for
requests waiting on a body, an approval or a status poll. Use a different secret
for each bot. Deleting or archiving the bound thread disables its token, and it
never silently moves to another conversation. A bare token without `threadId` is
rejected, including on bots that currently have just one thread.

The runtime runs the bundled MCP bridge from the source checkout with the same
bot, thread and token (replace the port with your server's actual address):

```sh
ZYNAI_HARNESS_URL=http://127.0.0.1:8799 ZYNAI_BOT_ID=$BOT_ID ZYNAI_THREAD_ID=$THREAD_ID \
  ZYNAI_COMMS_TOKEN=$TOKEN ZYNAI_EXTERNAL_RUNTIME=1 \
  node --experimental-strip-types server/drivers/agents-proxy.ts
```

The token is narrow by design: it is an agents-only capability for that bot's
pinned thread, and the server honours exactly three route types with it. They are
peer listing (`GET /api/internal/agents`), handing work over
(`POST /api/internal/coordinate-bots`), and checking the outcome
(`GET /api/internal/assignment-status`). Every other internal route (thread
opening, creating bots or rooms, skills, memory) answers 403. The bridge exposes
the standard tool set that every turn receives (see `docs/runtime-contract.md`,
section 9): `coordinate_bots` (work; a question via `consult: true`; a one-way
notice via `reply: "none"`) and the read-only `assignment_status`. Each call from
the standing capability roots its own job on the runtime with `reply: poll`. It
finishes without any turn once the teammates' work settles, while the runtime
fetches results through `assignment_status`, long-polling `wait_ms` (240 s at
most) against the root's `rootId` or a receipt's `requestId`, from that same
long-lived process, with no invented turn end. A hand-off that has settled does
not wake the bot's own engine on that thread. Peer access and approval settings
remain enforced. An idle teammate starts at once, and a busy one queues in the
runtime until a slot opens (`docs/runtime-contract.md`, section 2). Normal in-app
turns keep their dispatch timing.

These credentials remain on this server and are left out of workspace backups.
Restoring a backup keeps the registrations at the destination. Do not paste the
token into a chat or commit it to source control. All remaining server features stay behind the
owner's session or a per-turn capability.

The [external runtime fixture](verification/external-runtime.md) is the way to
verify this.

## A bot stuck on a failing command

A chat notice appears whenever a bot repeats an identical tool call, at 5, 10
and 20 times in one turn. That notice only tells you. The loop guard also tells
the bot. In a turn you are watching, when the same whole command, file edit or
app action fails the same way three times in a row (`loopGuard.steerAt`,
2-1000), the server puts one short note into the running turn asking the bot to
say in one line what is going wrong and to try a different approach. It never
stops such a turn by itself. A command that succeeds, or that fails differently,
ends the count, and so does a call that works for the same edit or action.
Commands and tools that wait for something to be ready (a health check, a poll,
`curl` against this computer, a job's status) get no note.

- To switch the note off, set `loopGuard.enabled` to `false` in `config.json`
  (or through `PUT /api/config`), or start the server with
  `ZYNAI_LOOP_GUARD=0`.
- Stopping the turn is a separate choice. Set `loopGuard.enabled` to `true` (or
  `ZYNAI_LOOP_GUARD=1`) and `loopGuard.stopAt` (2-1000, or
  `ZYNAI_LOOP_GUARD_STOP_AT`), and the turn is stopped at that many identical
  failures of a shell command in a row, with a line in the chat that names the
  command and offers Retry. With `enabled` set to `true` the note comes at five
  failures unless `steerAt` says otherwise, waits count too, and only shell
  commands are counted.

For unattended turns (a routine's, a webhook's) the guard is always on and ends
the turn after 20 identical failures in a row, whatever the settings above say.
See the section titled `Keeping unattended bots from spending on failures`.

The nudge requires an engine that takes a message mid-turn (`Claude Code`,
`Codex`, `Pi`, `Muse Code`). ACP agents cannot, so for them there is
only the stop, and only if you set it. Bots on API models get the same kind of
note from their own guard, inside the answer to the repeated call. Turns in a
room are not covered yet.

Bots on API models (`xAI`, `Mistral`, `Groq`, `Greenference`, `ModelGo`, `Cerebras`, `Meta`, `MiniMax` or an
OpenAI-compatible endpoint) end a turn as failed when a tool call that could
have changed something failed and the bot then answered. The bot is first sent
back once (twice for a model on this computer or network) to check what took
effect and put it right; the turn counts as done only if the tools it runs
after that succeed. With `loopGuard.enabled` set to `true`, `loopGuard.correctiveRounds` (0-5)
raises that number. A tool call that was denied is never sent back. A tool that
only reads (its server marks it `readOnlyHint`) and finds nothing does not fail
the turn: its step still shows as failed.

## Tool calls in one turn

API-model bots (`xAI`, `Mistral`, `Groq`, `Greenference`, `ModelGo`,
`Cerebras`, `Meta`, `MiniMax`, or any OpenAI-compatible endpoint) are limited to
200 tool calls per turn. Reaching that limit ends the turn with the notice
`Stopped after 200 tool calls without a final answer`, and unattended work
resumes from that point like any exhausted budget.

The cap can be changed through `maxTurnToolCalls` in `config.json`, anywhere
from 10 to 1000:

```json
{ "maxTurnToolCalls": 60 }
```

A number outside those bounds is pulled back to the nearest one, and a value
that is no number leaves the default of 200 in place; either way the server logs
a line.
The value is read as each turn begins, so an edit takes effect from the next
turn and needs no restart. A bot can be asked to make the change as well (the
settings tool names it `bots.maxTurnToolCalls`), but Settings offers no row for
it. Engines
running their own agent (`Claude Code`, `Codex`, `Pi`, `Muse Code`, the ACP
agents) have limits of their own, which this one leaves alone.

## Lead bots and teammates' skills

Switching teammates' skills on or off in a single call is something a lead bot
(Chief of Staff) can do, and how that goes is decided by `teammateSkills` in `config.json`:

- `"apply"` (the default): the lead bot's approval level governs the change, just
  as for its own skills. Inside a room, a card is always required first.
- `"ask"`: every change waits for an approval card from the person (chat or
  room); the approval level makes no difference, Full access included.
- `"off"`: the lead bot gets this refusal message:
  `Changing other bots' skills is turned off on this server, so nothing was changed.`,
  passes it on, and the action is not offered to it. People can still edit each
  bot's skills from that bot's own settings.

```json
{ "teammateSkills": "ask" }
```

Any other value falls back to `"apply"`, with one log line. A refusal or card
applies from the lead bot's next call, no restart needed, while the action drops
out of the lead bot's tool list at its next conversation or engine restart. With
Advanced mode on, the owner or an admin finds the setting as
`Lead bot can change teammates' skills` under
`Settings → You and your bots → Limits`, Asking a bot to change it uses
`bots.teammateSkills`. On a Team Cloud, the settings rules for team admins
apply, exactly as they do elsewhere.

## A turn that goes silent

The server ends a turn from which it received nothing for 20 minutes
(`ZYNAI_TURN_STALL_MS`) and says why in the chat. Engines report a tool only
only when it begins and when it finishes, so as long as any tool of the turn is still
running the turn may stay silent for up to `ZYNAI_TOOL_STALL_MS` (default 2
hours). Every event the turn emits restarts the silence clock, and time spent
waiting for a person or a computer is never counted. In both cases the turn ends
with the notice `no activity for N minutes`.

Both take whole milliseconds. `ZYNAI_TURN_STALL_MS` is never below 60000 (one
minute) and `ZYNAI_TOOL_STALL_MS` never below `ZYNAI_TURN_STALL_MS`. A value that
fails to be a positive finite number (blank, `65m`, `0`, negative, `Infinity`,
`1e309`) falls back to the default. Configure these through the server's
environment and restart. Every running turn is stopped by that restart.

Turns inside a room have an extra limit, `rooms.turnTimeoutMinutes` in
`config.json` (default 5 minutes, 1 to 1440, and a single conversation can
override it). It halts a member's turn that makes no progress for that duration.
During a tool call the turn may stay quiet for up to 60 minutes (the maximum an
MCP call can be configured for), or longer when the room's limit is larger. It
is independent of the two server-wide stall settings above.

## Keeping unattended bots from spending on failures

Anything that runs with nobody watching (a routine, an event, work that one bot
passes to another) is throttled when it keeps failing and capped when it keeps
going. None of it disables a routine or asks you a question. Whenever a limit
halts something, one line says so, either in the run row of the routine or in the
thread. Failures that originate in this server (can't start another process, disk
full, tool server down, AI signed out) are told apart from AI errors, since
repeating the work cannot cure them.

### Routines and incidents

A routine remains enabled no matter how many times it fails.

A failed run is retried once automatically, and only if a second attempt could
plausibly succeed: a rate limit, an overloaded or temporarily erroring provider,
or an engine that crashed or was killed for memory (that retry waits for room).
Tool servers that are down, a signed-out AI, a full disk, or engines that fail to
start make the run fail immediately. The retry carries a single brief line
telling it to complete the run. That line is used when the engine resumes a
session that already holds the routine's instructions, or when it replays a
conversation small enough to still contain them. In every other case (always on
a backup AI, after waiting out a usage limit, or for a routine calling a
/command) the instructions are sent afresh.

The settings below hold something back, with a one-line explanation shown in that
routine's run row or in the Chief's own chat named `Problems to look at`.

| Setting | Default | What it bounds |
| --- | --- | --- |
| `ZYNAI_ROUTINE_FAILURES_BEFORE_SPACING` | `3` | The runs of one routine that may fail in a row before its next scheduled runs are spaced out. A run that completes, a change to the routine, turning it on again, or a run that failed only because the bot's AI is signed out, out of credit or at its usage limit ends the streak and the spacing. The skipped runs share one row: "Skipped 12 scheduled runs because its last runs failed, so its next tries are spaced out". From `1`. |
| `ZYNAI_ROUTINE_FAILURE_SPACING_MS` | `3600000` (1 hour) | How long after the failure that starts the spacing the next run waits. From `60000`. |
| `ZYNAI_ROUTINE_FAILURE_SPACING_MAX_MS` | `14400000` (4 hours) | How long after each later failure the next run waits. Never below `ZYNAI_ROUTINE_FAILURE_SPACING_MS`. |
| `ZYNAI_CHIEF_INCIDENT_TURNS_PER_HOUR` | `6` | The turns a Chief of Staff is started for problems in an hour, across all the chats it hears about. Past that, the Chief is not started: you are notified of each such problem, and one line in its "Problems to look at" chat counts them, names the first five chats they came from and links the newest. From `1`. |
| `ZYNAI_STARTUP_ROUTINE_GAP_MS` | `1800000` (30 minutes) | On a server not started by the desktop app, how soon after the start that last ran them routines set to "Also run at Zyn AI startup" may run again. A start within that time leaves one row per routine: "Not run at 4 starts because Zyn AI started again soon after the start that last ran it". `0` runs them at every start. |
| `ZYNAI_ROUTINE_RESTART_STAGGER_MS` | `30000` (30 seconds) | The time between the runs a restart cut off as each starts again, so they do not all start at once. From `0`. |
| `ZYNAI_BURST_PART_MAX_RESTARTS` | `2` | The times a burst's part, or its merge, starts again after a restart cut it off. A part starts again only when its log shows nothing but known reads; otherwise it fails with a line that says why, and **Retry** runs it again. Past the limit the part fails with "Not started again: Zyn AI restarted while this part ran 3 times.", and the parts are posted as they came instead of merged. From `0`. |
| `ZYNAI_ROUTINE_RUN_LIMIT_HOURS` | `3` | The hours of work a routine run may do when its routine sets no limit of its own. From `1` to `24`. |
| `ZYNAI_ROUTINE_GOAL_RUN_LIMIT_HOURS` | `12` | The same for a room goal's run, which stays running across every member's turn. From `1` to `24`. |

A run ends once it has used up its limit, and the notice states which one: "Stopped: this run
went past the 3-hour limit". A routine that sets a limit of its own keeps
it, whatever the server's environment says.

A once-a-minute routine (`* * * * *`) remains valid and gets the same spacing.
Repeated identical failures are reported to you and the Chief a single time. Two
failures count as identical even if they differ in ids, paths, long numbers or
timestamps, but other exit codes, HTTP statuses or models make them different.
When a failure belongs to this server itself, the Chief is told not to retry.

Values that are not whole numbers within range fall back to the default. These
are set in the server's environment, and the server must be restarted afterwards.

### Hand-offs and unattended turns

Under the heading `A turn that goes silent` you find the limits for a turn that
someone is watching in the chat.

A turn nobody is watching is one begun by a routine, webhook or app event, or
work passed on by a bot from such a turn. When any of these limits is exceeded,
the turn is halted and a line naming the limit lands in its thread (and on a
routine's run row):

| Setting | Default | What it bounds |
| --- | --- | --- |
| `ZYNAI_UNATTENDED_TURN_MAX_MS` | `14400000` (4 hours) | The time one such turn may work. Time it waits on a person or a computer is not counted. From `60000`. |
| `ZYNAI_UNATTENDED_TURN_MAX_REQUESTS` | `400` | The requests one such turn may make to its AI. A usage report that names its call counts that call once however often it repeats; reports without a name count one call per step between tool calls; the tool calls count instead when that is the larger number. |
| `ZYNAI_UNATTENDED_TURN_MAX_DENIALS` | `5` | The permission requests of one such turn that may be denied or go unanswered (each unanswered one waits 15 minutes first). One a person denies is not counted. |
| `loopGuard.unattendedStopAt`, or `ZYNAI_LOOP_GUARD_UNATTENDED_STOP_AT` | `20` | The times in a row one shell command may fail the same way. For such a turn the loop guard (see "A bot stuck on a failing command") is on whatever `loopGuard.enabled` says, with its note at `loopGuard.steerAt` and its stop here, or at `loopGuard.stopAt` if that is lower. `2`-`1000`. |
| `ZYNAI_HANDOFF_MAX_FAILURES` | `5` | For work nobody is waiting on: work one request handed to other bots that may fail in a row, with none completing between. At that many the request is stopped with a line naming the last failure. |
| `ZYNAI_HANDOFF_MAX_TURNS` | `300` | For work nobody is waiting on: the turns one request may hand out in all, across every bot it hands work to. Nothing renews it. Past it no more work is handed out, and the bot that asked still gets one turn to wrap up what came back. |

The three `ZYNAI_UNATTENDED_TURN_*` settings and
`ZYNAI_LOOP_GUARD_UNATTENDED_STOP_AT` also take `off`; `loopGuard.unattended:
false` in `config.json` turns the loop guard off there too. A value that is not a
whole number inside the range reverts to the default. Put them in the server's
environment, then restart.

For hand-offs nobody waits on, failed work does not renew the request's hand-off
allowances (64 hand-offs, 96 turns, 48 wake-ups counted since work last
completed). Only completed work does. A person's own request is treated
differently: none of the limits above ends it merely because of failures. The
asking bot is resumed after each failure and decides. If handed-off work failed
for a reason that is expressed in the server's own failure vocabulary (never
something the bot wrote), the asking bot is informed. If the failure is this
server's (a process could not be started, or its disk is full), it is told that
retrying elsewhere fails identically. If it is a single teammate's own
configuration (tool server down, AI signed out), it is told which teammate is
affected, and that a different teammate could take it.

### Pausing every bot

Routines of a paused bot are skipped without fuss, leaving a row that says so.

**Pause all bots** (any bot's menu in the sidebar, under More) pauses all of
them in one go, including bots created afterwards. It works like `Pause bot`
([Pausing a bot, a department or all bots](pausing-bots.md)), and work in
progress stops as Stop does, and until **Resume all bots** each routine or
webhook run that comes due is let go with one line in its run log, "All bots
are paused, so <bot> won't take new work. To resume all of them, use any bot's menu in the sidebar." A message to a bot is refused with the same line. Resuming leaves
any bot or department that was paused individually still paused.

To halt spending immediately from a terminal:

```sh
zynai bots pause --all      # zynai bots resume --all undoes it
zynai stop --all            # or only stop the work running now, pausing nothing
```

Both are admin requests, so they need you signed in (`zynai login`),
except on a server you started with `zynai serve` whose loopback trust is
`owner` (see the section titled `Loopback trust: owner or service`). With a token
instead:

```sh
curl -X POST http://127.0.0.1:8799/api/paused -H "Authorization: Bearer $(cat ~/zynai-admin.token)" \
  -H 'content-type: application/json' -d '{"kind":"all","paused":true}'
```

There is no setting for it. The pause is saved in `paused-bots.json` in the data
directory and survives restarts until resumed.

## Updating

A self-hosted server tracks the stable channel, meaning a release that the
project's own hosted servers have run for 48 hours, published in
[`stable.json`](https://raw.githubusercontent.com/Ayyappan9115/zyn-ai-releases/main/channels/stable.json).
The `newest` channel follows every release and should not be used on a server you depend on.
The update check (`GET /api/updates/check`, `Check for updates` in the app) compares the
server with the stable version; `ZYNAI_UPDATE_CHANNEL=newest` makes it follow
every release instead.

No stable version is published yet.

Any server that the [installer](deploy-vps.md#quick-start-one-command-on-your-own-domain)
updates with `sudo /opt/zynai/update.sh`, which the installer puts there.
Its admins can also press `Update server` in the `Updates` row on the server's
own page in Settings (`Settings → Overview` for that server), which runs the same
script there. For a Docker checkout the button comes from
`sudo deploy/update-runner.sh --install`. Because the bots' sandbox is not yet on
for self-hosted servers (so a bot could request the same update), the runner
permits only the normal upgrade, once for each stable release, and never deletes
your own copy of the data.
For what it can and cannot do, and how it works, see
[What it can and cannot do, and how it works](deploy-vps.md#from-the-app-update-server)
in the VPS guide.

```sh
# Docker: copies the data, updates, rolls back if it fails
cd deploy && git pull && ./update.sh
git pull && pnpm install && sudo systemctl restart zynai          # from source
```

`deploy/update.sh` is the complete procedure for a Docker Compose install. It
fetches the stable image by digest, makes a copy of `/data` beforehand, and runs
a health check that covers whether an engine can still start a bot. On failure
the previous image and the copy are restored. Interrupting it is safe, so is
running it twice, and it continues after the terminal closes. It refuses to go to
an older version unless told with `--allow-older` (a server following a `newest`
build follows stable as soon as stable is newer than what it reports), and it
asks before restoring data left from an earlier unfinished update. For every
step, how rollback works and the exit codes, read
[the VPS page's update section](deploy-vps.md#update).

The [Linux npm service with a fixed prefix](deploy-vps.md#paths-a-and-c-npm-with-the-service-above)
is updated with `sudo ./deploy/update-npm.sh`, launched out of a checkout you
trust, on the server itself. Custom units are covered by the
[manual steps](deploy-vps.md#manual-update). For a foreground invocation,
`npx --yes zynai@X.Y.Z serve --tunnel` selects a particular published
release. Replace `X.Y.Z` with that version.

Desktop and phone apps accept any server version that was stable at some point in
the last 90 days. An older server still runs, but the app flags that it lags and
that newer features might not work until the server is updated.

On a restart, routines and queued work persist. A teammate turn that was in
flight runs once more at the next start, with a reminder to verify what it has
done so far, and the bot that requested it is informed. A person's own turn, and a
routine already running, are not rerun, and the conversation says it was
interrupted. Prefer updating between runs.

Stop the server before a filesystem-level backup so SQLite is copied
consistently. Take the whole app data directory plus, kept apart, the service
user's engine credentials, plus browser state, plus external workspaces. In
Docker the entire `/data` volume already holds the CLI homes. The exact scope and
the stop and start commands are in the
[instructions for backup and restore](deploy-vps.md#back-up).

### The doctor: checking and repairing the data

Think of the doctor as a checker for a server's data folder: it inspects the
folder and mends what can be mended with no loss. It runs on its own at the first
start of every new version, ahead of the server reading its data. It logs one
line per finding, and puts a short `doctor` summary into `/api/health` (visible
to the owner): the names of checks it repaired and of those left to you, never
any path. If the new version fails its health check, `update.sh` invokes that
version's doctor with `--fix`. When the doctor repaired something, the update
boots the new version a second time. Otherwise it rolls back.

You may also start it by hand as the server's user:

```sh
zynai doctor --data                 # check and report; changes nothing
zynai doctor --data --fix           # also apply the safe repairs (stop the server first)
zynai doctor --data --json          # the report as JSON
docker compose exec zynai zynai doctor --data   # Docker
```

`--data-dir DIR` aims it at a different folder. Exit code 0 means all is well
(after `--fix`, well by then), and 8 means a problem remains. On Linux and macOS,
`--fix` modifies nothing when any user other than the owner of the data folder
runs it. The checks are:

| Check | What it inspects | What `--fix` repairs |
|---|---|---|
| Data format | `data-format.json` | Never. Data written by a newer version blocks all repairs: install that version or roll back. |
| Data folder lease | `zynai-server.lease` | A lease a dead process on this machine left is retired. A live server means nothing is changed. |
| Folders | the data folder itself, `events` and `native` | Absent folders are created. |
| Bots and rooms | `bots.json`, `groups.json` | A damaged file is rebuilt from the complete temp file of an interrupted save. With no such copy, the damaged file itself is set aside and you receive restore instructions. Unreadable for this user? It is reported unchecked and left alone. |
| Unfinished saves | `<file>.<pid>.<id>.tmp` in the data folder's top level | Moved into the doctor's backup folder. |
| Engine-run records | `engine-runs/` | Copied into the backup: records whose process and server have both vanished. |
| Message database | `messages.db` | SQLite's `quick_check`. A write-ahead log above 64 MB is merged back into the database. Damaged databases are reported and never rewritten. A database that cannot be opened (permissions, a lock held by another program) counts as not checked, not damaged. |
| Private files | `config.json`, `sessions.json`, `bots.json`, `messages.db`, … | Made owner-only (0600), except on Windows. |
| Settings file | `config.json` | Never: it tells you `zynai config restore latest` when dated copies exist. |

Before any repair changes something, it copies the original into
`<data>/doctor-backups/<time>/`, plus a `manifest.json` listing what changed (the
previous mode for a file-mode change). Whenever a new run copies something, older
runs are dropped: everything past the ten newest, and then oldest first until the
older runs together fit under 2 GB. A run holding a copy of `bots.json` or
`groups.json` is kept at least 30 days regardless. The copies stay on the machine
where they were made, so a workspace backup does not include them.

At server start, the doctor reads `messages.db` end to end, and takes a copy ahead
of a checkpoint only when it and its write-ahead log total at most 256 MB, so
updates never wait on a large database;
`zynai doctor --data` does both at any size.

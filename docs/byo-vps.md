# Bring Your Own VPS

This page is the detailed reference for running a bot's Cloud desktop on a Linux
server you own. It covers SSH setup, security and the container's life cycle.
For a short, step-by-step setup, read the
[Your own VPS guide](../apps/docs/content/docs/computers/byo-vps.mdx).

Zyn AI and your agents stay on your own computer. When a bot needs a screen,
Zyn AI talks to the Docker daemon on your server through Docker's SSH
transport (`docker -H ssh://<alias>`). Each bot gets one managed, hardened Cua
container there. SSH is the only credential and the only surface the server
exposes. Zyn AI opens no public port, never stores your SSH key or passphrase,
and never runs an agent on the server.

## Is this the right choice?

Use this backend when you only want the server to host a bot's desktop. The
app and the agents keep running where they run now.

To move the whole Zyn AI server onto a VPS instead, follow
[Deploy on a VPS](deploy-vps.md).

## What you get

- A Linux desktop for each bot, inside a managed container. The bot drives it
  with the Cua tools.
- A live picture of the screen in the Screen panel and in conversations.
- Choosing **Cloud desktop** and the **Your own VPS** backend for a bot builds
  or starts its container.
- Auto reuses a container that is already ready. The per-bot switch **Start VPS
  automatically** (off by default) lets Auto create or wake the container.
- Scheduled and manually started routine runs always start the container. If
  the server cannot be reached, they do not fall back to the desktop on your
  computer.
- **Take control**, on this computer or from a paired desktop client. The
  noVNC viewer listens only on a random `127.0.0.1` port on the host, through
  an SSH `-L` tunnel to the container's private bridge address. The tunnel
  closes shortly after you hand control back. VNC is never published on the
  VPS.
- A paired desktop client reaches the screen through a short-lived relay tied
  to that device (managed HTTPS or Tailscale). This works only after the host
  has turned on cloud desktop access for that device in Settings, Devices.

## Requirements

On your computer:

- The Docker command-line client, version 18.09 or newer. That is the version
  that added `docker -H ssh://`. You need only the client. No local Docker
  daemon is needed.
- An OpenSSH client.

On the server:

- A running Docker daemon on x86_64 or arm64 Linux. The Cua image build
  handles both.
- An SSH user in the `docker` group, so `docker info` works without `sudo`.

> Membership in the `docker` group is equivalent to root on that machine.
> Trust the server completely, and keep it dedicated to your bots.

Podman cannot stand in for the Docker client here. The backend runs only
`docker -H ssh://<alias>`.

### Install the Docker client

Install the client only. Pick your system:

| System | Command |
| --- | --- |
| macOS | `brew install docker` |
| Windows 10 or 11 | `winget install -e --id Docker.DockerCLI` |
| Debian or Ubuntu | `sudo apt install docker-ce-cli` (from Docker's apt repository) |

Windows also needs the OpenSSH client (`ssh.exe`), which ships with Windows 10
version 1809 and later.

## The SSH alias

Zyn AI connects only through a named `Host` entry in your own
`~/.ssh/config`. You type that name in Settings, AI, Other services, in the
**Your own server (SSH)** panel, in the field **SSH settings name**.

An alias is 1 to 128 characters: letters, digits, dots, dashes and
underscores, beginning with a letter or digit.

### A host key comes first

Connect once by hand so SSH can record the server's host key:

```sh
ssh my-vps true
```

Zyn AI never accepts a host key for you. Until you do this, a new host simply
fails to connect.

### A recommended alias

This block belongs in your own `~/.ssh/config`. It suits macOS and Linux.

```sshconfig
Host my-vps
  HostName 203.0.113.7
  User deploy
  IdentityFile ~/.ssh/id_ed25519
  ControlMaster auto
  ControlPath ~/.ssh/cm-%r@%h-%p
  ControlPersist 60m
  ServerAliveInterval 15
  ServerAliveCountMax 3
  ConnectTimeout 10
```

The three `Control` lines share one SSH connection between commands, so each
Docker command takes milliseconds instead of a fresh login. They work on macOS
and Linux only. The keepalive and timeout lines make a dropped server fail
quickly (about a minute, or ten seconds to connect) instead of freezing a
turn.

### The SSH file Zyn AI writes

On macOS and Linux, Zyn AI also writes its own SSH settings to `ssh/config`
inside its data folder. The data folder is `~/.zynai`, or the folder named
by `ZYNAI_DATA_DIR`. The file is rewritten each time the server starts, so do
not edit it.

- It includes your `~/.ssh/config` first and `/etc/ssh/ssh_config` last, so
  anything your alias sets wins.
- It fills in only options you left unset: `ControlMaster auto`, a
  `ControlPath` of `cm-%C` in a private folder, `ControlPersist 10m`,
  `ServerAliveInterval 15`, `ServerAliveCountMax 3` and `ConnectTimeout 10`.
- A small `ssh` shim at `ssh/bin/ssh` in the data folder goes first on the
  `PATH`. It runs `ssh -F` with that file, so Docker's own SSH transport uses
  the same settings.
- The tunnel for the live desktop opens its own connection (`ControlPath=none`),
  so closing it never cuts a connection that Docker commands share.
- If the data folder's path is too long for an operating-system socket path
  (an 80-byte budget), the control socket lives in a private folder named
  `/tmp/zynai-ssh-<uid>-<12 hex characters>`. It has mode 700, and Zyn AI
  refuses it if it is a symbolic link or belongs to another user. The config
  file itself stays in the data folder.

Windows OpenSSH cannot share connections. On a Windows computer that runs Zig
Bot, nothing is generated and no `Control` options are added. Keep the three
`Control` lines out of your alias there.

## One server for each bot

The alias in Settings is the default for every bot. A bot can use a different
server instead. New bots start on the default server.

**Per bot.** Open the bot's Bot Access settings. The field **Server (SSH
alias)** takes an alias, then **Save**. Leave it blank to use the default
alias from Settings, AI, Other services. This writes the `vpsAlias` field of
that bot in `bots.json`. Leave the field out to use the default.

**Named servers.** Under the default alias, the **Named servers** section
keeps a list you can pick from. Fill in **Name** and **SSH settings name**,
then press **Add**. The list is stored in `config.json` as `vpsServers`, for
example:

```json
{ "vpsServers": [{ "name": "Home lab", "sshAlias": "home-lab" }] }
```

Each entry can also carry `memoryGb` and `cpus`. A name is 1 to 60 characters
of plain text. Every alias can appear once, and there is room for at most 20
entries. Only owner and admin sessions see this list.

Once a bot uses a VPS, its settings show a picker titled **Pick a server for
this bot**. Its choices are **Default server ({alias})**, each named server and
**Another SSH alias…**, followed by **Save**. The picker writes the same
`vpsAlias`. Saving or removing a named server never moves a bot.

The bot's own server wins for everything about that bot: provisioning, status
checks, previews, screenshots, watched desktop sessions, computer tools and
clean-up when the bot is deleted.

The inventory **Computers on your self-hosted VPS** lists the computers on every
server in use and tags each with its alias. In the app it sits under Settings,
Desktops & browser, in **Desktop details**. That section appears when Advanced
mode is on, and only to admins.

### Moving a bot or changing the default

- A bot cannot move to another server while its computer still lives on the old
  one.
- The default alias cannot change while a computer it manages still exists.

First remove the computer, either with the **Remove** button in that inventory
or by hand:

```sh
docker -H ssh://old-server rm -f zynai-vps-<bot>-<hash>
```

A server you cannot reach never traps a bot. Moving, switching computers and
deleting all go ahead, and the app tells you what may be left behind and the
command that removes it later. Clearing or changing the default alias works the
same way, and the app lists the command that finds this installation's
leftover computers.

Only an SSH name-lookup failure, a failed connection or a timeout counts as
unreachable. A server that answers but refuses (a changed host key, a Docker
error) keeps its alias until it can be listed.

## A server that sleeps when idle

Some providers pause a server that has no traffic. On macOS and Linux you can
teach Zyn AI to wake it. Put an executable script named `wake` in the SSH
folder inside the data folder (`~/.zynai/ssh/wake` by default).

When the server cannot be reached, Zyn AI runs the script once with the alias
as its only argument, then tries the connection again once. The script gets up
to two minutes. If it exits with an error, the last 1000 characters of its
error output appear next to the SSH error. Without the file, nothing changes.
Only someone who can write to the data folder can add it.

```sh
#!/bin/sh
# ~/.zynai/ssh/wake: $1 is the SSH alias Zyn AI could not reach.
my-provider resume "$1" && my-provider wait-ready "$1"
```

## A machine on your Tailscale network

Any x86_64 or arm64 Linux machine with Docker can host bots: a home server or a
spare desktop. The bot gets its own container and never takes over the
machine's screen.

1. On that machine, install Docker and Tailscale, sign in to Tailscale and add
   the SSH user to the `docker` group.
2. On the computer that runs Zyn AI, join the same tailnet. Add an alias whose
   `HostName` is the machine's MagicDNS name or its `100.x` address:

   ```sshconfig
   Host home-box
     HostName home-box.your-tailnet.ts.net
     User deploy
     IdentityFile ~/.ssh/id_ed25519
   ```

3. Test it by hand, then test Docker:

   ```sh
   ssh home-box true
   docker -H ssh://home-box info
   ```

4. Enter `home-box` as the alias in Settings, AI, Other services (or as one
   bot's server). Then choose the Your own VPS backend for the bot.

The same trust rules apply. Tailscale does not close ports that are already
open, so firewall SSH and Docker to the tailnet only. If something fails, see
[Troubleshooting](#troubleshooting).

## Security

- **No published ports.** Zyn AI refuses a container that publishes any port.
  It checks this before every attach.
- **Loopback only.** The live view travels over SSH to the container's private
  bridge address. On your computer it is bound to loopback.
- **A small firewall.** Open SSH only on the server, ideally only from your own
  address.
- **Only the alias is saved.** The name goes into `config.json` (and `vpsAlias`
  into `bots.json`). Keys, passphrases and agent state stay with SSH.
- **Aliases stay home.** Settings and bot records sent to paired phones and
  shared-workspace members show only whether a server is set. An SSH or Docker
  error inside a conversation can still quote a server name.
- **A hardened container.** It uses the bridge network, private IPC and cgroup
  namespaces and dropped capabilities. It has no host mounts or devices, and it
  is never removed automatically.
- **Checks on reuse.** Zyn AI checks ownership, the pinned image and the
  isolation settings before reusing a container. A container that fails is
  refused, not repaired.

## The container's life cycle

Each bot has one container named `zynai-vps-<bot>-<hash>`. Its labels use the
same prefix. Use the name when you run
`docker rm` by hand.

- `<bot>` is up to 12 lowercase letters and digits taken from the bot's ID. It
  reads `bot` when none are left.
- `<hash>` is the first 12 hex characters of the SHA-256 of the bot's ID.

The name stays the same across restarts and does not depend on the display
name. The container lives on the bot's server.

### Defaults and limits

A new container gets these values:

| Setting | Default |
| --- | --- |
| Memory | 4 GiB, with no extra swap (`memory-swap` equals `memory`) |
| CPUs | 2 |
| Process limit (`--pids-limit`) | 4096 |
| Shared memory (`--shm-size`) | 512 MiB |
| Restart policy | `unless-stopped` |

These are creation defaults. An existing container may keep its own limits,
unlimited budgets or another restart policy, including `no`. Zyn AI never
resets or recreates a container to enforce the defaults. A container that still
carries the old process limit of 512 is raised once to 4096 automatically.

Set the limits in Settings, AI, Other services, in the **Your own server (SSH)**
panel:

- **Memory per bot (GB)**: a whole number from 2 to 128.
- **Processor cores per bot**: a whole number from 1 to 64.

You can set them for the default server and, separately, for each named server.
An empty value on a named server uses the default server's value. Until you
change them, the default server uses 4 GB and 2 cores. The config keys are
`vps.memoryGb` and `vps.cpus`, plus `memoryGb` and `cpus` inside each
`vpsServers` entry.

When a limit changes:

- A new container takes it at once.
- A stopped container takes it at its next start, because `docker update` runs
  before the start.
- A running container keeps its old limit until it stops. Nothing is recreated.

When you save, Zyn AI asks the server's Docker engine for its size
(`docker info --format '{{.NCPU}} {{.MemTotal}}'`, with a 20 second limit). It
refuses cores or memory the machine does not have, for example "The total for
{server} is {cores} CPU cores. Pick no more than {cores}." A server that does
not answer does not hold the save up.

### Actions

- **Provision** happens when you choose Cloud desktop for a bot, or press
  **Prepare your VPS's desktop** in the panel. It builds the pinned Cua image
  on the server if needed, creates the container if it is missing, starts it
  if it is stopped, and waits until the desktop answers.
- **Start** wakes an existing, stopped container. It never creates one.
- **Sleep** stops the container. Its files stay.
- **Idle stop** stops a running desktop on its own after it has gone unused for
  the idle window. Set the window in `config.json` as `vpsIdle.timeoutMinutes`,
  a whole number from 5 to 1440. The default is 480, which is eight hours. The
  stop is skipped while a turn, a routine, a preview or a watched session is
  using the desktop.
- **Remove** is up to you. Run `docker -H ssh://my-vps rm -f <container>`, or
  press **Remove** in Settings. Zyn AI never deletes a container by itself.

Only one create, start or stop runs at a time for each container.

### What survives

Sleeping and starting keep the container's files. Removing the container wipes
them. That includes the recreate after a Cua image upgrade, because a container
pinned to an older image is refused. Treat the container's files as
disposable, and copy anything you want to keep off the server first.

### Auto and the VPS

Auto only reads the state by default. It attaches to a container that is
already running and checked. With no fallback to your own computer, the turn
still runs, so work that needs no screen is not blocked. The bot is told why
the VPS is unavailable and what to do, so it does not claim screen work it did
not do. A scheduled run fails and says why.

Turn on **Start VPS automatically** for a bot to let Auto prepare or wake its
container.

You may see these messages in the app: "Your VPS has no ready desktop", "Your
VPS's desktop isn't ready yet", "The desktop on your own machine isn't
running", **Open VPS settings** and **Start your VPS's desktop**.

Each turn checks the container when it starts, because the computer tools
connect into the running container. Turns that start together share one check.

### Several turns at once

A bot has one container, and any number of its threads (chats, tasks and
routines) can have the VPS attached. The desktop goes to the first thread that
calls a computer tool and stays with that turn until it ends. A thread that
never touches the computer tools is never held up.

A thread that has to wait shows a row such as "Waiting for its turn on this
computer, 2nd in queue", followed by who holds the desktop. When the wait ends
you see "Computer free, continuing after waiting ..." or "Stopped waiting for
the computer after ...".

- A computer call waits up to 45 seconds. Then the model is told the desktop is
  still taken and should wait with another call, such as a screenshot, instead
  of ending its turn. `ZYNAI_COMPUTER_CALL_WAIT_MS` can shorten this wait.
- A call that waited more than 5 seconds is not performed, because it could
  outlast the engine's limit for one tool and run twice on a retry. The model
  calls again, and that call acts at once.
- The longest wait is 30 minutes by default (`ZYNAI_COMPUTER_WAIT_MAX_MS`). The
  turn is parked, names who holds the desktop, and resumes by itself when it is
  free.
- A call made while a person has Take control waits for them the same way. After
  they hand control back, that call is not performed, because the screen may
  have moved. The model takes a fresh screenshot.
- Zyn AI does not wait for a person's hold that is older than the longest
  wait. The bot stops and says it is waiting for control to come back.

## Troubleshooting

Normal screen refreshes should not stop a new turn with "the VPS is being
prepared". Turn setup waits for a pending preview, and overlapping requests to
prepare the desktop share one operation. Stop and Delete stay exclusive.

If a Docker command over SSH times out, Zyn AI cleans up that command's Docker
and SSH processes before it lets go. Retrying is up to you. A command that
could change something is never replayed automatically.

Work from the cheapest check to the dearest:

1. Run `ssh my-vps true`. It should print nothing. A password prompt means your
   key or agent is not set up. A host-key prompt means you have not made the
   first connection by hand.
2. Run `docker -H ssh://my-vps info`. It should print server details. A
   permission error means the user is not in the `docker` group.
3. In the bot's Screen panel, choose Cloud desktop with the Your own VPS
   backend. The first provision pulls and builds the Cua image on the server,
   which can take several minutes.
4. Read the panel's status. It reports problems in this order: alias not
   configured, daemon unreachable, image missing, container missing or
   stopped, container unmanaged or unsafe (ports, mounts, hardening), desktop
   not ready. Each message names its fix.

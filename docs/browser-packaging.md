# Browser-ready packages and the bot browser

Zyn AI's desktop installers ship the pinned `agent-browser` engine and a Chromium Headless Shell. A fresh install needs no browser download. This is an automation browser for bots, not headed Google Chrome.

Browser access is on by default for the workspace (in Settings) and for each bot (in its computer panel). If either switch is off, the bot gets no browser. Bundling never overrides that.

This page is for users, admins and release maintainers. It covers how the browser ships and where Zyn AI finds it, which Chrome runs, sign-ins, what a bot's browser may reach, how processes are cleaned up, and how packaged browsers are checked and updated.

## Package layout and lookup

Every desktop packaging command runs `pnpm build:browser` (`node scripts/prepare-browser.mjs`). `package:prepare:win` and `package:prepare:linux` pass `--target win32-x64` or `--target linux-x64`, and `package:mac` runs it too. The script downloads verified vendor archives and stages them in `dist-native/browser/<platform>-<arch>`. electron-builder copies that folder into the app as `Resources/browser-engine` on macOS, or `resources/browser-engine` elsewhere (`extraResources` in `electron-builder.yml`).

The packages built are:

- macOS, arm64 and x64 (dmg and zip);
- Windows x64 (nsis and zip);
- Linux x64 only (AppImage, deb and rpm).

`electron-builder.yml` has no Arch package target. Arch users build the package themselves, as `docs/linux-desktop.md` describes. The bundle specification in `server/browser-bundle-release.ts` lists the targets `darwin-arm64`, `darwin-x64`, `linux-arm64`, `linux-x64` and `win32-x64`.

Electron gives the server `ZYNAI_RESOURCES_PATH`. The server finds the engine in this order (`resolveAgentBrowserBinary` in `server/browser-engine.ts`):

1. `ZYNAI_AGENT_BROWSER_PATH`. If it is set and the file is missing, the browser is unavailable. There is no fallback.
2. The complete bundle: the manifest, the engine, Chrome and the licenses must all be present. An incomplete bundle fails closed with "The desktop app's browser bundle is incomplete. Reinstall or update Zyn AI."
3. The engine installed in the data folder.
4. `agent-browser` on `PATH`.

`AGENT_BROWSER_EXECUTABLE_PATH` still overrides the browser executable. Profiles, cookies and downloads are user data. They are never packaged.

## Setup by installation

**Desktop installers** (macOS DMG or ZIP, Windows x64 NSIS or ZIP, Linux DEB, RPM or AppImage). The engine and a fallback browser ship with the app. Open a bot's screen (**Bot's screen**) and choose **Browser**. If it is off, turn it on in Settings, **Desktops & browser**, group **Browser**, row **Built-in browser**. Also turn it on in the bot's settings, **Access**, card **Browser**, with the switch **Let this bot use a built-in browser**. If the bundle is incomplete, reinstall or update. For a portable archive, extract the whole archive.

**npm server.** An admin opens a bot's Browser panel and chooses **Install the browser**. The panel says "Browser not installed" until then. The download is about 160 MB, once. From a terminal, run `zynai browser install` as the account that runs the server, adding the same `--data-dir`. Other ways to run the same command:

- from an unpacked npm tarball: `node cli.js browser install`;
- from a source checkout: `pnpm zynai browser install`.

`browser status` with the same entry point checks the engine. It exits 0 when the engine is ready and prints `browser engine: agent-browser <version> at <path>` plus the Chrome it chose. When the engine can be installed, it suggests the install command. The flag `--with-deps` works only on Linux and only with `install`. It is an error elsewhere, and with `status`.

After an install, it tells you to run `serve` as the same user and to turn the browser on in Settings, **Desktops & browser**, and per bot.

The install downloads the pinned `agent-browser` into the data folder after a size and SHA-256 check. Then it runs `agent-browser install` for Chrome, with a 10 minute limit.

**Docker and Podman.** The standard server image includes the engine, Chromium and the libraries. The Dockerfile links `/opt/zynai-browser/chrome` and sets `AGENT_BROWSER_EXECUTABLE_PATH=/opt/zynai-browser/chrome`. A custom image must add the browser and its libraries, and you must recreate the container.

**iPhone and Android.** The app connects to a workspace. The browser runs on that host.

### Linux host libraries

The desktop packages include the browser executable. If the browser reports a missing library, install the one it names with your package manager.

- Ubuntu: `sudo apt install ./ZynAI-<version>-<arch>.deb`. The package name is `zynai`. It depends on `apparmor`, `libgbm1` and `libasound2`.
- Fedora: `dnf install` the RPM.
- Arch: `pacman -U` a package you built.
- AppImage: it uses the host's libraries and sandbox policy. On an Ubuntu host that restricts unprivileged user namespaces, use the DEB so the browser gets its AppArmor policy.
- npm server on Debian or Ubuntu: run `sudo -H npx --yes zynai browser install --with-deps` once. Then run `zynai browser install` as the server user. The npm package and its command are both called `zynai`.
- Other distributions: install the missing libraries with the package manager.

For a VPS, see [give the bots a browser](deploy-vps.md#give-the-bots-a-browser-optional).

## Which Chrome the bots' browser runs

Zyn AI picks one Chrome per machine (`server/browser/chrome/resolve.ts` and `install.ts`):

1. **Installed Google Chrome**, unless an organisation manages it. It looks in the macOS app bundle `com.google.Chrome` (in `/Applications` or `~/Applications`), the Windows App Paths registry or Program Files, and `/opt/google/chrome/chrome` on Linux. Management shows up as `/Library/Managed Preferences/(<user>/)com.google.Chrome.plist`, the registry key `HKLM\SOFTWARE\Policies\Google\Chrome`, or any `.json` in `/etc/opt/chrome/policies/managed`. Bots get their own profiles. Your own Chrome profile is never touched.
2. Otherwise **Chrome for Testing 153.0.8010.47** (`CHROME_FOR_TESTING_VERSION`). It is downloaded once to `<data>/tools/chrome/<version>/<platform>/`, checked against a pinned size and SHA-256 before unpacking, then moved in with one rename. Pins exist only for `darwin-arm64`, `linux-x64` and `linux-arm64`. A browser call that arrives during the download waits up to 45 seconds, then reports progress. To measure a new pin, run `node --experimental-strip-types scripts/pin-chrome-for-testing.ts [--version V] [--keep DIR] PLATFORM...`. The platforms are `win64`, `linux64`, `linux-arm64`, `mac-x64` and `mac-arm64`. The script writes nothing.
3. A Linux desktop without Google Chrome, and any platform without a pin, keep the bundled headless shell.

The choice never changes while the server runs.

On servers and in Docker, `AGENT_BROWSER_EXECUTABLE_PATH` names the image's browser, or the Chrome that `agent-browser install` put in place. On a Linux server where `agent-browser` already finds a browser (Chrome, Chromium or Brave on `PATH`, or a complete Puppeteer or Playwright Chromium in its cache), it keeps that one. Otherwise it downloads as in step 2. `ZYNAI_CHROME_PATH` names one explicitly. An engine given by `ZYNAI_AGENT_BROWSER_PATH` keeps its own choice unless a Chrome is also named. A named path that contains `chrome-headless-shell` selects the headless shell.

To roll back, set `ZYNAI_BROWSER_LEGACY_SHELL=1`. It forces the headless shell, with `agent-browser` still driving it.

`zynai browser status`, the server's startup log and `browserEngine.chrome` in the configuration status all name the choice, for example "Google Chrome 155 (installed)".

**What sites see.** The chosen Chrome reports what it reports when headed, read from the binary once per version. That means its own user agent without `HeadlessChrome`, and its own client hints (brands, full version list, platform version and architecture). Chrome for Testing reports Chromium brands, and Google Chrome reports its own. Nothing is invented.

`agent-browser` starts Chrome through a generated launcher at `<data>/browser/chrome-launcher.sh`. On Windows this is a windowless `chrome-launcher-<hash>.exe`, built once with the system C# compiler so no console opens. Where that can't be built, it is `chrome-launcher.cmd`. The launcher adds:

- `--disable-blink-features=AutomationControlled`;
- `--user-agent`, and `--screen-info` for the primary display;
- `--lang` when known;
- on a server, the server's `TZ` (Windows ignores `TZ`);
- `--use-mock-keychain` on macOS and `--password-store=basic` on Linux, so a bot's Chrome never touches your keychain or keyring. On macOS it runs with your real home, so no keychain dialog appears.

A second DevTools connection (a sidecar) gives every page, cross-site frame and worker matching client hints before it runs. Override the defaults with `ZYNAI_BROWSER_SCREEN`, `ZYNAI_BROWSER_LANG` and `ZYNAI_BROWSER_TIMEZONE`.

To check what sites see, run `node --experimental-strip-types scripts/verify-browser-identity.ts --public`. It reads the identity on a loopback probe page in a throwaway home. With `--public` it also visits four public bot-test pages, read-only. Other flags are `--chrome PATH`, `--engine PATH` (or `ZYNAI_AGENT_BROWSER_PATH`), `--out DIR` and `--session-prefix PREFIX`.

## Signed-in sites and My Chrome

Settings, **Browser profiles** (also reachable from a bot's Browser panel) lists signed-in sites under **Signed-in sites**. Each has **Sign out of {site}**, and there is **Sign out of every site**. It works on desktop, server and Cloud, whether the browser is open or closed. It also lists other cookies, each with **Clear**.

A shared profile can use **My Chrome** instead of the built-in browser. That is your own running Chrome. It helps with sites that refuse the automated one, such as Google sign-in. To set it up, open `chrome://inspect/#remote-debugging` in Chrome and turn remote debugging on. Chrome then asks you to allow the connection. This needs Chrome 144 or newer. That version comes from Chrome itself, and this tree can't check it.

My Chrome works:

- in the desktop app;
- on My Cloud (a personal Cloud home only), with a Mac or PC that lends its Chrome. That computer lends it only through its own capability, which is off by default, and only over the device link, to the DevTools port the computer finds itself. Only your own conversations and routines use it. Team Cloud profiles stay built-in. See [Your Chrome](cloud-pro.md#your-chrome).

On a self-hosted server, add `cdpUrl` to each My Chrome profile in `config.json`, then restart:

```json
{
  "browserProfiles": [
    { "id": "scout-chrome", "name": "Scout Chrome", "browser": "chrome", "cdpUrl": "http://127.0.0.1:9333" },
    { "id": "chief-chrome", "name": "Chief Chrome", "browser": "chrome", "cdpUrl": "http://127.0.0.1:9444" }
  ]
}
```

The rules for a profile (`server/browser/config.ts`):

- `id`: lowercase letters, digits, `_` and `-`, 1 to 40 characters, and not `guest`.
- `name`: 1 to 40 characters.
- `browser`: only `chrome`.
- `cdpUrl`: a port from 1 to 65535, or an `http(s)` or `ws(s)` URL. It is allowed only when `browser` is `chrome`.
- `partitionId`: optional.

A My Chrome profile without `cdpUrl` uses `browserEngine.attachCdpUrl`. That key is read from `config.json` only, never from the environment. Switching a profile to Built-in in Settings removes its `cdpUrl`. Each address must be a separately running Chrome if you want separate tabs and sign-ins. Keep DevTools endpoints on a network you control. Assign each bot its profile in its Browser panel.

## What a bot's browser can reach

Every Chrome that Zyn AI starts for a bot sends all its connections through an egress gate. The gate is a SOCKS5 server on `127.0.0.1`, one per browser session, run by the server (`server/browser/egress/gate.ts`). It resolves names itself and checks every address it gets. So redirects and DNS rebinding reach nothing the gate refuses. It carries bytes only, so TLS, HTTP/2 and WebSockets are unchanged. Loopback goes through it too (`--proxy-bypass-list=<-loopback>`). WebRTC sends no UDP around it. With no gate, there is no connection.

You can add an upstream proxy. In Settings, **Desktops & browser**, in the **Built-in browser** group, set the row **SOCKS5 proxy**. An owner or admin can set it. It is saved as `browserEngine.egress.proxy` in the form `socks5://host:port`, with no credentials or path and at most 512 characters. The gate still resolves and checks locally, and passes only a checked public IP to the proxy. Local, private, Zyn AI's own, link-local and metadata destinations never go through it. New connections use it at once. My Chrome keeps your own Chrome settings.

The built-in browser follows the app language for Chrome's locale and Accept-Language. `ZYNAI_BROWSER_LANG` wins.

| Destination | Desktop | Self-hosted server | Zyn AI Cloud |
| --- | --- | --- | --- |
| The public internet | Yes | Yes | Yes |
| Zyn AI's own ports (loopback and this machine's addresses) | No | No | No |
| Other ports on this computer | Yes, by `localhost` or address, but not by a public name | Only servers a bot's own processes opened (Linux), or ones allowed in config. With **Allow sites hosted on this server** on: yes, by `localhost`, an address, or a name that points at the server's own addresses (not a public name that points at loopback) | Only servers a bot's own processes opened |
| The local network (`10/8`, `172.16/12`, `192.168/16`, `100.64/10`, `fc00::/7`) | Yes, unless `browserEngine.egress.localNetwork` is `false` | Only what `browserEngine.egress.allow` lists, or all of it with **Allow sites hosted on this server** on | No |
| Link-local and metadata (`169.254/16`, `fe80::/10`, `fd00:ec2::254`, `100.100.100.200`) | No | No | No |
| `0/8`, and multicast | No | No | No |
| `198.18.0.0/15` (benchmarking range, also used by Fake-IP DNS) | Treated as local network, or as this computer if it holds the address (own ports stay closed) | Always refused (`fakeIp`) | Always refused (`fakeIp`) |

On a server or Cloud the `198.18.0.0/15` check happens before the SOCKS5 upstream setting is consulted. If Fake-IP DNS hands out these addresses, make the resolver that the Zyn AI process uses return real public IPs. In Docker, check DNS from inside the container.

Zyn AI's own ports are: the server and its webhook receiver; the desktop client relay; the companion, its control page and gateway; the Vite dev server; the Local VM viewer; every port the server process has listened on; ports the desktop app reports; each gate; `agent-browser` stream servers; and Chrome DevTools ports. Servers add the HTTPS edge (8080), the Caddy admin API (2019) and fleet workspace ports.

"A bot's own processes" means the processes in the session of an engine running a bot's turns. A dev server a bot started keeps counting after its shell exits. Platforms other than Linux can't tell, so only allowed destinations are reachable there.

To open specific addresses on a server, list them in `config.json`:

```json
{ "browserEngine": { "egress": { "allow": ["192.168.1.0/24", "10.0.0.5:8080", "127.0.0.1:9000"] } } }
```

An entry is an address or a CIDR with an optional port. An IPv6 address with a port is bracketed: `[fd12::1]:443`. There can be up to 64 entries of up to 64 characters each. `localhost` covers both loopbacks, so `127.0.0.1:9000` also allows `[::1]:9000`, and the other way round (that port only). Own ports, metadata and link-local stay closed whatever is listed. A Cloud and a shared company workspace ignore the list.

The switch for the whole server is in Settings, **Desktops & browser**, row **Open local sites**, switch **Allow sites hosted on this server** (`browserEngine.egress.localNetwork: true`). It is off by default. Only the server's owner or an admin sees it, and not on a shared company workspace. It opens this server's sites and its local network. Own ports, metadata and link-local stay closed, even through a private address such as a Docker host gateway. A public name that resolves to loopback is still refused. It applies to new connections.

When a connection is refused, the bot's next browser result says so. The first three destinations appear by name and the rest as a count, up to 20 per result, each destination once, with the reason. For example: `The page tried to reach "127.0.0.1:8799" (blocked: Zyn AI's own service)`.

On a Cloud, a few extra rules apply (`egress/reddit.ts` and `home-sites.ts`). The browser never opens Reddit. The refusal tells the bot to use the Reddit connected app or ask the person. A few sites that block data-centre addresses (`instagram.com`, `youtube.com` and related hosts, `google.com` and its country variants) load through the person's lent connection.

The tool `agent_browser_read` reads only the page that is already open. `agent-browser` would otherwise fetch a given address with its own HTTP client, around the browser and the gate (as of version 0.37). So Zyn AI offers no `url` parameter and refuses a call that passes one. The bot opens the address first with `agent_browser_open`.

My Chrome does not go through the gate. The server never treats a browser as its owner (see [a browser signs in](self-hosting.md#a-browser-signs-in)). The companion's control page needs its per-launch token.

## Process hygiene

Each built-in browser is an `agent-browser` daemon plus its Chrome. The daemon runs in its own session and Chrome in its own process group, so neither stops when Zyn AI does. A daemon that is never closed keeps its Chrome until the engine's one-hour idle timeout. The rules are the same on desktop, server and Cloud.

**Closing.** A close request answers before the daemon exits (about 150 ms on a Mac). A browser counts as closed when the engine no longer lists it and nothing in the process tree read before the close is still running. Past the deadline, the daemon gets `TERM` alone first, so it can save sign-ins. After a short grace it gets a group kill, then a pid kill for strays (`taskkill /T` on Windows), and Chrome's temporary profile folder is removed. Zyn AI only acts on a pid file that names this session's daemon: the same `agent-browser` binary, with `AGENT_BROWSER_DAEMON=1` and the session name in its environment (Windows checks the image twice). It matches by start time, so a recycled pid is never signalled. A browser that is not running is never sent `close`, because the CLI would start a daemon just to stop it. On Linux it reads `/proc`, so images without `ps` work.

**Idle.** Unused browsers close after `browserEngine.idleTimeoutMinutes` in `config.json`. It is a whole number from 0 to 60, where 0 means never close. The default is 10. On a Cloud home it is 3, and 0 also means 3 there. In Settings the row is **Close browsers left idle for**, with options `{n} min` and **Never**. Cloud does not offer **Never**.

What counts as use:

- any bot call, including listing tools, a call waiting behind another, page-health reads, recorded steps and `fill_login` typing;
- a running turn that used the browser;
- a person holding it or using it through a Browser panel: opening, click, key, address, taking or handing back control.

A preview frame holds off a close only while someone is taking control. A panel that only watches does not keep the browser open. It says the browser closed and offers to open it again. There is no auto-reconnect. Saved sign-ins stay. The next bot call reopens the browser and tells the bot that pages are gone. A temporary browser saves nothing, and the bot is told the sign-ins went too. A My Chrome profile is never closed.

**Leftovers.** Zyn AI sweeps at start, every minute and at shutdown. It only touches this data folder's browsers (each bot's, each built-in profile's, temporary ones). Their names carry a data-folder tag. On a Cloud home it also closes, within a minute, a browser of a bot that no longer exists (a `bot-` session). Deleting a bot or a profile closes its browser and erases its saved sign-ins, using the `agent-browser` that Zyn AI installed (on a Cloud home, the image's own). If `agent-browser` is found only on `PATH`, the running browser is closed and nothing more. A Chrome whose daemon was killed (out of memory, or by hand) is found by the session in its environment, stopped, and its profile removed. Anything else under the same `HOME`, such as your own `agent-browser` sessions, is left alone. The exceptions are sessions whose names collide with this data folder's profile names (old non-random ids like `work`), and a copy of this data folder under the same `HOME`. The sweep treats those as its own. Windows lists no environments, so a Chrome whose daemon was killed isn't found there.

**Containers.** Chrome's helper processes need a reaper and shared memory.

- The server image uses `tini` as its entrypoint (`ENTRYPOINT ["/usr/bin/tini", "-s", "--"]` in the Dockerfile).
- A Chrome started where `/dev/shm` is under 512 MB or missing gets `--disable-dev-shm-usage` (`server/browser/chrome/shm.ts`).
- `compose.yaml`, `deploy/docker-compose.yml` and `deploy/podman/compose.yaml` all set `init: true` and `shm_size: 512m`. Desktop containers use `--shm-size 512m`.
- If a server's entrypoint was replaced, so it runs as PID 1, it says so in one log line and restarts itself under the image's `tini`.
- `agent-browser` 0.39.0 adds `--no-sandbox` and `--disable-dev-shm-usage` when it sees `/.dockerenv` or `/run/.containerenv`, runs as root or under CI, or finds `docker`, `kubepods` or `lxc` in `/proc/1/cgroup`. A runtime that shows none of these, such as Kubernetes on cgroup v2, is covered by the `/dev/shm` check.
- The Cloud home image has the same `tini` entrypoint. On Fly Machines, Fly's init is PID 1 and `tini` collects beneath it. With plain `docker run`, `tini` is PID 1.

See [running on a container platform](self-hosting.md#running-on-a-container-platform-railway-render-kubernetes-cloud-run).

## Video recording

The engine is pinned to `agent-browser` 0.39.0 (`AGENT_BROWSER_VERSION` in `server/browser-engine-release.ts`) on macOS and Linux. Its `record start` and `record restart` commands (documented at <https://agent-browser.dev/recording>) record the active page at 30 frames per second by default, or at another rate with `--fps` (1 to 60). They save a video file, not a live view. They need `ffmpeg` on the server's `PATH`, with `libvpx` for WebM or `libx264` for MP4. `agent-browser doctor` reports these optional dependencies. They are not bundled or required. A higher frame rate costs CPU and disk.

Zyn AI's browser panel has no recording control.

## Linux sandbox

On Ubuntu 24.04, use the `.deb`. Its package hooks (`build/linux-after-install.sh` and `linux-after-remove.sh`, with the profile source `build/linux-zynai-browser.apparmor`) load a narrowly scoped AppArmor profile named `zynai-browser`. It grants user namespaces to exactly one file: the root-owned headless shell at `/opt/Zyn AI/resources/browser-engine/chrome/chrome-headless-shell-linux64/chrome-headless-shell`. The hooks do not turn off the browser sandbox, and they do not change the global user-namespace restriction.

The Linux install root is `/opt/Zyn AI`, with the executable `zynai`.

An AppImage can't install the policy. On a restricted Ubuntu, use the DEB. For a self-hosted server on a restricted Ubuntu, see [the Ubuntu 24.04 browser sandbox](deploy-vps.md#ubuntu-2404-browser-sandbox). See also [linux-desktop.md](linux-desktop.md).

Zyn AI never turns Chrome's sandbox off on a host. It shows manual steps instead (`server/browser/chrome/host-setup.ts`). Inside the container image, that is different, since the container is the boundary.

## Release verification and updates

Versions, URLs, sizes and SHA-256 values live in `server/browser-bundle-release.ts`. The headless shell is 153.0.8010.47 for each target, and the engine's pins come from `server/browser-engine-release.ts`. Upstream `agent-browser` has pins for `darwin-arm64`, `darwin-x64`, `linux-arm64`, `linux-x64`, `linux-musl-arm64` and `linux-musl-x64`.

- Every cached download is rechecked.
- Preparation lists the whole vendor tree, including licenses.
- `scripts/after-pack.mjs` (electron-builder's `afterPack`) rejects missing resources, changed bytes and wrong executable architectures before signing.
- macOS signing changes native bytes. So signed packages are checked by code signature and runtime tests, not by upstream hashes. macOS also verifies that the browser binaries are signed with the app's team identity.

To check a real browser, run:

```sh
node scripts/smoke-browser-bundle.mjs --resources /absolute/app/resources [--target <platform-arch>] [--check-only]
```

On macOS the resources folder is `/absolute/ZynAI.app/Contents/Resources`. On Linux, run it unprivileged against the installed deb at `/opt/Zyn AI/resources`. The script makes its own empty home and local web page. It checks automatic discovery, navigation, typing and clicking, the loopback command relay (`server/browser-relay.ts`), screenshot delivery, and cookie and storage isolation between two bots. Then it removes only its own fixture. It uses no model account and no user profile. A cross-target `--check-only` run checks the layout only. It is not evidence that the browser runs.

Run the check natively on macOS, Windows and Linux before publishing. See also the browser gates in [releasing.md](releasing.md).

Browser updates ride a reviewed app release. Review new vendor targets and license contents, update every platform's pins, run preparation, the tests and the native package gates, and ship promptly for security fixes. The desktop bundle has no independent automatic browser updater. Full Google Chrome and its proprietary Widevine component are not bundled. Upstream notices and provenance are in [third_party/browser/README.md](../third_party/browser/README.md).

The unit tests for this area are `scripts/prepare-browser.test.mjs`, `server/browser-engine-release.test.ts` and `server/browser/chrome/*.test.ts`.

### Windows engine version

Windows uses the official `agent-browser` 0.39.4 build (`WINDOWS_VERSION` in `server/browser-engine-release.ts`), 18034688 bytes with SHA-256 `be19a109a004f84c367d7913c22b8046390b3e0e5241f9f6c7e83c7bacd22aae`. Releases before 0.39.3 can hang on Windows when a newly started background browser holds the tool call's output pipes open (<https://github.com/vercel-labs/agent-browser/pull/2160>), so do not pin the 0.39.0 Windows binary. The Windows version has its own managed install folder. Desktop packages use their bundled engine. Explicit executable overrides stay user-managed.

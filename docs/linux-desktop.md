# Ubuntu Desktop

Zyn AI runs on Ubuntu 24.04 LTS (x86_64) as a desktop beta. The Electron
package carries the harness server inside it, so an installed build needs no
Node.js, pnpm, Swift or terminal to run.

This page is for people who install and run Zyn AI on Ubuntu or another Linux,
and for contributors who build and check the Linux packages. To give a bot a
Linux desktop on your own server instead, see [byo-vps.md](byo-vps.md).

## What works

- A native Electron window with the embedded server, on GNOME with Xorg and on
  GNOME with Wayland.
- Local Claude, Codex, Gemini and other configured agent CLIs, and Grok Build.
- Chat, streaming turns, approvals, bot-to-bot messages and local storage.
- Composio connected apps and self-hosted VPS cloud desktops.
- Documentation and OAuth links, which open in your default browser.
- A view-only screen preview, on Xorg and on Wayland. On Wayland the native
  portal chooser picks the screen, and a PipeWire stream stays open until you
  stop it.
- Opt-in local control on Xorg, through a bundled and pinned Cua Driver. It draws
  no cursor overlay over your screen.

A preview is not control. On Xorg, a bot can use This computer only when you
have turned on local control (**Turn on local control (Beta)**) and assigned the
bot to **This computer**. Every action it asks for goes through approval. On
Wayland local control stays off, and any opt-in saved earlier is cleared, until
real-seat acceptance evidence shows its input safety. An automatic Wayland helper
install, native on-device dictation and ARM64 are not available.

## Download packages

Take the latest release from
[zyn-ai-releases](https://github.com/Ayyappan9115/zyn-ai-releases/releases/latest).
All releases are listed on the
[releases page](https://github.com/Ayyappan9115/zyn-ai-releases/releases).

| File | Use |
|---|---|
| `ZynAI-amd64.deb` | Recommended. APT resolves the dependencies and the install sets up the browser sandbox. |
| `ZynAI.AppImage` | Portable. |
| `SHA256SUMS-ubuntu-x64.txt` | Checksums of both. |

Each file also exists with its version in the name, such as
`ZynAI-<version>-amd64.deb`. The unversioned names are copies that
`pnpm release:downloads` makes with `scripts/stable-downloads.mjs`.

The Linux packages are built on a Mac. Their contents, architectures, file modes
and install scripts are checked, but they have not yet been started on a Linux
computer. To build them yourself, see [Build packages](#build-packages).

## Build packages

You need Ubuntu 24.04 x86_64 or a Mac, Node.js 24 or newer, and pnpm 10.33.0
(through Corepack). The source repository is private, so you need access to it.

```sh
git clone https://github.com/Ayyappan9115/zyn-ai.git
cd zynai
corepack enable
pnpm install --frozen-lockfile
pnpm package:linux
```

`pnpm package:linux` prepares the app, stages the Cua Driver and runs
electron-builder for an AppImage and a `.deb`. The files land in `release/`:

- `ZynAI-<version>-amd64.deb`
- `ZynAI-<version>-x86_64.AppImage`

For an `.rpm` as well, run `pnpm package:linux:rpm`. It also writes
`ZynAI-<version>-x86_64.rpm` and needs `rpmbuild` (`sudo apt install rpm` on
Ubuntu, `rpm-build` on Fedora). `scripts/require-rpmbuild.mjs` stops at once if it
is missing.

`pnpm verify:packages` opens the finished packages and checks that they hold
only x86-64 Linux code, the pinned hashes, the file modes, the install scripts,
the desktop entry, the licences and the update feed. It starts nothing. It takes
`--dir RELEASE_DIR` and `--platform win32|linux`. On a Mac the Cua Driver cannot
run, so the check uses its pinned hash, its header and its embedded version.

The AppImage uses a static runtime, so it needs no `libfuse2`.

## Install and run

Install the `.deb` with APT, which pulls in what it needs:

```sh
sudo apt install ./ZynAI-amd64.deb
```

Then open **Zyn AI** from the GNOME launcher. To remove it:

```sh
sudo apt remove zynai
```

For the AppImage, make it executable and run it. A file you built yourself is
`release/ZynAI-*-x86_64.AppImage`. A downloaded one is `ZynAI.AppImage`.

```sh
chmod +x release/ZynAI-*-x86_64.AppImage
./release/ZynAI-*-x86_64.AppImage
```

### Fedora and RPM

Fedora support comes from the community. A normal release does not include the
`.rpm`, because it cannot be built on a Mac. Build it with
`pnpm package:linux:rpm`, then:

```sh
sudo dnf install ./release/ZynAI-*.rpm
sudo dnf remove zynai
```

An update downloads the new package, copies the rpm install command and opens a
terminal. RHEL, openSUSE and Silverblue are untested, so use the AppImage there.
Recent Fedora is Wayland-only, so **This computer** stays unavailable. Chat,
screen preview, Cloud desktop and Private desktop still work.

### Arch Linux and EndeavourOS

Arch is not an official target. The AppImage runs there. You can also build a
pacman package and install it:

```sh
pnpm package:arch
sudo pacman -U release/ZynAI-*.pacman
```

Releases and CI do not build the pacman package, and it is untested. On a
minimal Arch install, the AppImage needs these libraries first:

```sh
sudo pacman -S --needed fuse3 gtk3 nss alsa-lib libcups mesa
chmod +x ZynAI.AppImage
./ZynAI.AppImage
```

This was tried with an older AppImage on a current Arch image.

### Update

Zyn AI checks for updates and downloads them in the background. Nothing
restarts until you choose **Restart to update**.

- **Debian and Ubuntu.** One password prompt appears, through `/usr/bin/pkexec`,
  and the update installs with `apt-get`. The downloaded file is copied to a
  folder only root can read and is checked against the checksum in the update
  feed first. A mismatch is refused. If you close the prompt, the update stays
  ready to try again.
- **No prompt possible** (an SSH session, no desktop, no `pkexec`). Zyn AI copies
  the `sudo apt-get install` command, opens a terminal and says why. Set
  `ZYNAI_UPDATE_INSTALL=terminal` to always use the terminal.
- **AppImage.** The file is replaced on restart, with no password.
- **rpm and pacman.** Zyn AI hands the install command to a terminal.
- **A tree copied from another distribution's package**, such as an unpacked
  `.deb` on Arch. Zyn AI says that no package manager can install it and names
  `https://github.com/Ayyappan9115/zyn-ai-releases/releases/latest/download/ZynAI.AppImage`.

## The bot browser on Ubuntu 24.04

The desktop packages carry the agent-browser engine and Chromium Headless Shell
in `resources/browser-engine`. There is nothing else to download. The build step
is `pnpm build:browser`, and [browser-packaging.md](browser-packaging.md) has the
rest.

Use the `.deb`. Its post-install script (`build/linux-after-install.sh`):

- makes the browser tree owned by root;
- sets `chrome-sandbox` to mode 4755;
- loads an AppArmor profile named `zynai-browser` into
  `/etc/apparmor.d/zynai-browser`. The source is
  `build/linux-zynai-browser.apparmor`, which ships as
  `resources/zynai-browser.apparmor`. It allows user namespaces for exactly
  `/opt/Zyn AI/resources/browser-engine/chrome/chrome-headless-shell-linux64/chrome-headless-shell`.

The sandbox stays on, and the machine-wide restriction on user namespaces is not
changed. An upgrade refreshes the rule, and removing the package deletes it
(`build/linux-after-remove.sh`). The package depends on `apparmor`, `libgbm1` and
`libasound2t64 | libasound2`. See Chromium's
[note on AppArmor user-namespace restrictions](https://chromium.googlesource.com/chromium/src/+/main/docs/security/apparmor-userns-restrictions.md).

An AppImage cannot install system policy. On a host that restricts unprivileged
user namespaces, its bundled browser can report "No usable sandbox". Install the
`.deb`. Never add `--no-sandbox`, switch AppArmor off for the whole machine or
allow executables under your home folder.

App data lives in `~/.zynai`. Electron keeps its own browser data and window
state in the app's user-data folder under `~/.config`. A bot's browser access is
on by default for a workspace and a bot, and approving what it does stays
explicit. There is no separate Chrome engine.

## Develop the desktop shell

Run three terminals:

```sh
pnpm dev:server
pnpm dev
pnpm dev:desktop
```

`pnpm dev:desktop` stages cloudflared for this computer and starts Electron. To
try a package-shaped build without making installers:

```sh
pnpm package:linux:dir
./release/linux-unpacked/zynai
```

## Agent CLIs are found on your PATH

Apps that GNOME launches do not get your shell's `PATH`. Zyn AI keeps the `PATH`
it inherited and adds the folders below that exist: `~/.local/bin`,
`~/.npm-global/bin`, `~/.claude/local`, `~/.volta/bin`, `~/.bun/bin`,
`~/.asdf/shims`, `~/.local/share/mise/shims`, `~/.deno/bin`, `~/bin`, each
`~/.nvm/versions/node/*/bin`, and `/usr/local/bin`. It also asks your login shell
for its `PATH` in the background.

If a CLI still is not found, start Zyn AI from a terminal with the folder added:

```sh
ZYNAI_EXTRA_PATH=/your/custom/bin ./release/ZynAI-*-x86_64.AppImage
```

Restart Zyn AI after you install a CLI or sign in to one.

## Xorg and Wayland

Screen preview works on both. When both `WAYLAND_DISPLAY` and `DISPLAY` are set,
Zyn AI treats the session as Wayland first, so capture cannot get around the
portal. The chooser, select, persistent stream, cancel, end and retry steps have
been checked on a real Ubuntu 24.04 GNOME Wayland session.

Open a bot's **Screen** tab and find the card **Preview this computer**. A preview
never starts by itself when the app or the panel opens.

- **Xorg.** Choose **Start preview**. It captures the primary monitor directly.
- **Wayland.** Choose **Pick a screen**. The GNOME portal chooser opens once. The
  stream stays until you choose **Stop preview**, close the panel, GNOME ends
  sharing, or you quit.

If you cancel, or sharing ends, the button becomes **Try again**. Zyn AI never
reopens the chooser by itself. A preview carries no screen audio, and Zyn AI does
not remember the monitor after a restart.

Local control does not depend on the preview. A `DISPLAY` that XWayland provides
never gets around the Wayland gate.

## Enable local control

Local control uses the bundled Cua Driver 0.63.3 command-line tool and its
cursor-theme sidecar. The card shows "Beta · Ubuntu 24.04 GNOME/{session} · Cua
Driver 0.63.3".

On GNOME with Xorg:

1. Open a bot's **Screen** tab and find the **Local control** card.
2. Choose **Turn on local control (Beta)**.
3. Wait for **Ready**.
4. Assign a bot to **This computer**.

To stop, choose **Turn off local control**. The card's **Guide to local control**
link opens this page. Once it is on, the bots you assign can look at the active
desktop and ask for mouse and keyboard actions, and each local action checks with
you first. There is no driver to download and no terminal command, `chmod` or
daemon to set up.

How it behaves:

- The driver daemon runs with `--no-overlay`. Actions use a private logical
  cursor, so with the overlay off `move_cursor` does not move your physical
  pointer.
- When an NVIDIA driver is loaded, Electron uses software rendering. Zyn AI looks
  for `/proc/driver/nvidia/version` and `/sys/module/nvidia`
  (`electron/linux-gpu.mjs`). On NVIDIA and libGLES the GPU process once left an
  invisible window holding focus. Other GPUs keep acceleration. Software rendering
  costs about one CPU core. Set `ZYNAI_LINUX_GPU=off` to force software
  rendering, or `ZYNAI_LINUX_GPU=on` to force the GPU.
- On Wayland, **This computer** is unavailable and an older saved opt-in is reset
  to off, with private file permissions. Sign out and pick an Xorg session
  (**Ubuntu on Xorg**) on Ubuntu before 25.10. Ubuntu 25.10 and later, and Fedora,
  offer none, so use **Cloud desktop** or **Private desktop** there. Turning
  Wayland back on needs real-seat evidence, and no environment variable overrides
  it.
- **Auto** never routes to your own desktop on Linux, and no approval for a Cloud
  or Private desktop can authorize it.

### Where the driver comes from

| Item | Value |
|---|---|
| Source | Cua driver-rs 0.63.3, from [trycua/cua](https://github.com/trycua/cua/releases) |
| Source commit | `4d37ba81f116c42285254bfcd6c8bc0c784ec8e2` |
| Archive | `cua-driver-rs-0.63.3-linux-x86_64-binary.tar.gz`, 30,510,965 bytes |
| Archive SHA-256 | `b971e8a2ed66f731337e5a315b7c15e657a1aeb1bf9fadf31384c43f652b5d78` |
| Packaged driver SHA-256 | `093ebb94fd15b6c0a1b2b39794279d3531a1d4cd20a2864e142455193329b3e7` |
| Cursor theme SHA-256 | `d537a56473730abf25161d851e50ea2bfd816da74738b90ce6525605ddb9fcbf` |

Upstream release assets can change, so the build trusts a reviewed digest and not
upstream's own checksums. Packaging checks the archive's size and checksum, its
member names, types and sizes, and the hashes inside. It extracts only the two
executables. Nothing downloads or updates at run time.

Beside the binary ship the Cua MIT licence, the Inter font's SIL OFL 1.1 licence,
the dependency licence texts, the locations of MPL source and a CycloneDX SBOM.
The reviewed records are in [third_party/cua-driver](../third_party/cua-driver/).
The driver adds about 14 to 21 MiB to a compressed package. Its ELF needs glibc
2.30 or newer and Ubuntu's usual X11, XInput and xkbcommon libraries.

Permissions:

- An AppImage's SquashFS can write root-owned folders as 0755 or 0775. The
  verifier accepts either, as long as it is consistent.
- An AppImage copies the pinned binaries into a private 0700 stage and checks
  their hashes again.
- A `.deb` upgrade repairs the package-owned path to `root:root` 0755. Its
  post-install script secures `/opt/Zyn AI`, `resources`,
  `resources/cua-linux-x64`, `cua-driver` and `cua-cursor-theme`.
- The runtime sits outside the ASAR archive. In a packaged build neither
  `CUA_DRIVER_PATH` nor a `PATH` entry replaces it. The one exception is Omarchy's
  `/usr/bin/cua-driver`.
- On Xorg the runtime uses private sockets and the standard permission mode,
  asks approval for each action, suppresses telemetry and update checks, checks
  the driver's identity strictly, starts without an overlay and cleans up after
  itself.

### Known issue: Qt applications crash on Xorg

On Xorg, each local-control session creates and removes virtual `uinput` pointer
and keyboard devices. On current Qt (reported with Qt 6.11.3, X11 plugin) this
crashes Qt applications through a use-after-free in Qt's XCB plugin. Telegram
Desktop, Kate, Krusader and flameshot have been reported to crash with SIGSEGV.
Qt 6.4 and 5.15 did not crash, while Qt 6.8.3 and 6.10.1 on Ubuntu 24.04 did. A
control run without Cua crashed too. The fix belongs in the driver, as a
persistent-device mode that has not shipped. See the upstream reports
[7325](https://github.com/trycua/cua/issues/7325),
[8451](https://github.com/trycua/cua/issues/8451) and, for Cinnamon,
[8197](https://github.com/trycua/cua/issues/8197).

## Omarchy (Hyprland, experimental)

[Omarchy](https://omarchy.org) is Arch with Hyprland. On it, **This computer** works
only when Cua's Hyprland plugin is on. The plugin gives bots two agent seats,
`Cua-Agent` and `Cua-Agent-2`. Other Wayland desktops keep the gate closed.

1. Install and start the AppImage as in
   [Arch Linux and EndeavourOS](#arch-linux-and-endeavouros).
2. Install `cua-driver-bin` and `cua-hyprland-plugin`. Turn the plugin on as the
   [Cua Omarchy guide](https://cua.ai/docs/cua-sdk/guides/omarchy) describes. In
   Lua that is `hl.config({plugin = {cua = {enabled = true}}})`, and in the older
   syntax `plugin:cua:enabled = true`. Then run `hyprctl reload`.
3. Check that `hyprctl -j cua:status` reports `"state":"input_v3_candidate"` and
   `"configured":true`, with its input transport ready.
4. In Zyn AI's **Local control** card, choose **Turn on local control (Beta)**,
   wait for **Ready**, and assign a bot to **This computer**.

Until the plugin is on, the card says "Needs a plugin" and links to the "Omarchy
guide from Cua". **Try again** checks again. The card's meta line reads
"Experimental · Omarchy (Hyprland) · Wayland".

How Zyn AI decides (`electron/cua-hyprland.cjs`):

- The session counts as Hyprland only if `HYPRLAND_INSTANCE_SIGNATURE` is set
  (matching `/^[\w.-]{1,200}$/`) and `XDG_CURRENT_DESKTOP` or
  `XDG_SESSION_DESKTOP` names hyprland.
- It runs `/usr/bin/hyprctl -j cua:status`, never one found on `PATH`, with a
  two-second limit, on every start.
- It is ready only if the plugin is loaded and configured, the state is
  `input_v3_candidate`, the name is `cua-hyprland-plugin`, the input protocol is 3
  or higher, the transport is ready and the ABI matches.
- It prefers the system driver only if `/usr/bin/cua-driver` is owned by root and
  not writable by others, `pacman -Qo` (`/usr/bin/pacman`) says `cua-driver-bin`
  owns it (and its symlink target), and the package version names the binary
  that answers `--version`, in the bundled minor line at or above 0.63.3.
  Otherwise it uses the bundled driver with `CUA_DRIVER_RS_ENABLE_WAYLAND=1`.
- It never bundles the plugin.

What works: native Wayland apps that bind agent seats (GTK 3 and 4, Qt 6) take
background clicks, typing, scrolls and drags, though Qt 6 refuses background
keys. Chromium, Chrome and Electron apps bind only your seat, so background input
is refused, and bots are told to open web pages in their own browser. XWayland
windows, Unicode and IME input, several keyboard layouts and modified pointer
gestures are outside the plugin's contract. An approved foreground action moves
the keyboard focus and the pointer and does not put them back. Every action goes
through approval.

## Check a package change

```sh
pnpm typecheck
pnpm test
pnpm check:electron
pnpm build:cua:linux
dbus-run-session -- xvfb-run -a pnpm smoke:cua-x11-input
pnpm package:linux:offline
pnpm verify:packages --platform linux
node scripts/verify-linux-package.mjs
pnpm smoke:linux-package
```

`pnpm build:cua:linux` needs the network and stages the driver against its pinned
checksum. `pnpm package:linux:offline` stages it offline, so the builder caches
must already exist. Also available are `pnpm smoke:deb-command` (give it the path
of a `.deb`; it needs Docker or Podman) and `pnpm smoke:linux-update`.

`scripts/verify-linux-package.mjs` checks the `.deb` metadata, the desktop
identity, the dormant Cua resource tree and its provenance, the SquashFS and DEB
folder modes, the runtime path policy, and that the binary hashes match across
all artifacts. `pnpm smoke:linux-package` starts the unpacked app and the
AppImage without `--no-sandbox`. It proves that the embedded server and the
interface work while an optional Composio broker stalls, that an old local-control
opt-in is cleared, and that no Cua executable starts on Xorg or on a simulated
Wayland session. Only a real-seat acceptance matrix can allow Wayland to be turned
on again.

## Troubleshooting

### An agent CLI is missing

Run the CLI in a terminal, finish signing in, then restart Zyn AI. Use
`ZYNAI_EXTRA_PATH` if the CLI lives in an unusual folder. Please report the
install location so it can be added.

### A bot needs computer tools

Choose **Cloud desktop** with your own VPS (see [byo-vps.md](byo-vps.md)) or
**Private desktop**. **This computer** is disabled on Wayland. On Xorg, enable it
from the **Local control** card first.

### Local control is not ready

On Xorg, choose **Try again** and read the reason. Do not install a driver by hand
or change modes with `chmod`. An upgraded `.deb` repairs the modes. On Wayland the
card points you to an Xorg session or a cloud desktop and has no enable button.

### Screen preview does not start

On Xorg, `echo "$XDG_SESSION_TYPE"` should print `x11`. On Wayland, confirm that
`xdg-desktop-portal` and the GNOME portal backend are running, then choose **Try
again**. Cancelling never triggers a second prompt.

### The AppImage does not start

```sh
chmod +x ZynAI-*-x86_64.AppImage
file ZynAI-*-x86_64.AppImage
```

Run it from a terminal to see its messages. Do not install `libfuse2`. If it says
"No suitable fusermount binary found on the $PATH" or "Cannot mount AppImage,
please check your FUSE setup", install `fuse3` (Ubuntu, Debian and Arch). If a
`lib*.so` file is missing, install the libraries listed under
[Arch Linux and EndeavourOS](#arch-linux-and-endeavouros).

### A phone on the same Wi-Fi cannot pair

The phone connects to TCP port 8810 on this computer (`ZYNAI_COMPANION_PORT`
changes it). A host firewall that drops incoming connections blocks it, and the
phone only says it could not reach the computer. Omarchy turns `ufw` on and denies
incoming traffic, while stock Ubuntu ships it off. While a pairing code is open,
the pairing panel tells you when `ufw` is on and no rule allows the port.

Either turn on **Anywhere, through Zyn AI**, which needs no open port, or run:

```sh
sudo ufw allow 8810/tcp
```

Zyn AI never changes your firewall. Also check for a guest network or client
isolation on your router.

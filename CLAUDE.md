# Project Context: NixOS Configuration & Pi Agent

This repository contains the NixOS configuration for multiple hosts using the **Coltrane** (columnar Nix) pattern. It also defines a highly customized `pi` agent environment with various MCP servers and extensions.

## 🛑 Working rule: changes go in here, not in `$HOME`
Hand-editing anything under `/home/marv` (`~/.config/...`, symlinks, config files) is not a fix -- it is invisible to the next `nixos-rebuild switch` and to everyone reading this repo. Every change is a change to a tracked file here, then a build to prove it. Concretely:
- **No `mv`/`rm`/`sed -i` on files in `~`.** If a stale *unmanaged* file blocks something, say so and name it; the user decides.
- **Font/theme/app settings** live in `home-manager/modules/<app>.nix`, never in a generated file. Generated files under `~` are outputs (`~/.config/gtk-3.0/settings.ini`, `~/.config/fontconfig/fonts.conf`, `~/.config/ghostty/config`): read them to verify, never write them.
- **Verification** is still allowed to read `~` (and `/proc`, `journalctl`) -- that is how a claim gets evidence.
- A runtime state fix that only exists in the live session (e.g. restarting `wayle` so it drops a stale in-memory fontconfig) is *reported*, not performed.

## 🛠 Core Architecture

### NixOS Setup
- **Pattern**: Coltrane (Columnar Nix). Host configurations are isolated in `hosts/<hostname>/`.
- **Secrets**: Managed via `sops-nix`. All sensitive tokens and passwords must be declared in `hosts/<hostname>/secrets.nix` and stored in an encrypted `.yaml` file.
- **Channels / `pkgs.unstable`**: The system builds on **nixpkgs stable (26.05)**. `nixpkgs-unstable` is imported exactly **once**, centrally, inside `overlays/default.nix`, and exposed as the attribute **`pkgs.unstable`** (a plain import: our overlays — `overlays/additions.nix` + `overlays/modifications.nix` — apply to the main channel only, so our packages are always `pkgs.<name>`; one that needs unstable picks it in `pkgs/default.nix` via `pkgs.unstable.callPackage`). There is **no `pkgsUnstable` specialArg** — reach unstable packages via `pkgs.unstable.<name>` in any NixOS or home-manager module (home-manager uses `useGlobalPkgs = true`, so it shares the system's overlaid `pkgs`). This deliberately avoids the "1000 instances of nixpkgs" antipattern of scattering `import nixpkgs-unstable {…}` across modules. `import` (not `.legacyPackages`) is required so `allowUnfree` can be set. Convention in package lists: **bare name = `pkgs.unstable`** (via `with pkgs.unstable;`), **`pkgs.<name>` = stable pin**.
- **Pi Agent**: A reusable NixOS module now living in its **own repo** (`git+https://git.xsfx.dev/xsteadfastx/coding-agent.git`, input `coding-agent`), imported here as `nixosModules.coding-agent = inputs.coding-agent.nixosModules.coding-agent-raw`. The `-raw` variant deliberately does NOT bundle home-manager (this repo's hive already imports it) or its own overlay (this repo's overlay wiring is entangled with the single-nixpkgs-unstable setup, so it stays local). Configured via the `codingAgent.*` option tree (enabled per-host, e.g. `hosts/coltrane/coding-agent.nix`).

### Pi Agent Layout (in this repo)
- `overlays/coding-agent.nix` — defines pi + MCP packages (pinning `pi` to a release), sourced from the single central `pkgs.unstable` via the overlay's `final` fixed-point; it imports no nixpkgs of its own. It is one entry in `overlays/default.nix`'s `composeManyExtensions` list (next to `additions`, `modifications`, `unstable`, `nixpak`), which is the one overlay `modules/base` applies (`nixpkgs.overlays = [ overlays.default ]`). Consolidated this way so `nixpkgs-unstable` is imported **exactly once** for the whole repo.

### Pi Agent Layout (in the coding-agent repo)
The module source lives at `modules/coding-agent/` in the external repo: `default.nix` (options + the `symlinkJoin` bundling pi + extensions + MCP packages), `build-extensions.nix`, `mcp-registry.nix`, `wrapper.nix` (`mkSecretWrapper`), `skills.nix`, `plugins.nix`, `check-wrapper.nix`, `check-mcp.nix`, `test-nixos.nix`.

### Pi Agent Extension Pattern
To add a new MCP server to the agent (edit the external repo):
1. If the package is not already on `pkgs`, add it to the external repo's `overlay.nix` (sourced from its nixpkgs-unstable).
2. Register the logical name → `{ bin, command }` mapping in its `modules/coding-agent/mcp-registry.nix`.
3. Enable the server per-host under `codingAgent.mcpServers.<name>` (e.g. in `hosts/coltrane/coding-agent.nix`), supplying `args`/`env`. A bare `{ }` entry is enough for non-secret servers — the module resolves `bin`/`command` from the registry.
4. If the server needs secrets, put the sops `*_FILE` paths in `env`. Any env key ending in `_FILE` triggers the secret wrapper automatically (see Grafana below).

### Plugin packs (superpowers + ponytail)
Two upstream Claude-Code plugin packs: **obra/superpowers** (TDD/debugging/planning)
and **DietrichGebert/ponytail** (minimalism). Fetched once in the coding-agent repo's
`plugins.nix`, shared by both agents via native loading (extensions for pi, plugins
for Claude). Bump: edit `rev`/`hash` in the repo's `plugins.nix`, push, then
`nix flake lock --update-input coding-agent` + `nixos-rebuild switch`.
Lifecycle: requires pi/Claude restart to take effect.

## ⚠️ Known Issues & Critical Workarounds

### Grafana MCP Authentication Bug
- **The Bug**: The upstream `mcp-grafana` binary ignores the `GRAFANA_SERVICE_ACCOUNT_TOKEN_FILE` environment variable, resulting in `401 Unauthorized` errors.
- **The Fix**: The generic `mkSecretWrapper` (the coding-agent repo's `wrapper.nix`) wraps `mcp-grafana`. Using the standard `_FILE` convention, it cats each `*_FILE` env var (a sops-managed path supplied in `env`) into the real env var (suffix stripped: `GRAFANA_URL_FILE` → `GRAFANA_URL`) before `exec`. The module auto-wraps any server whose `env` contains a `*_FILE` key; the coltrane host configures this in `hosts/coltrane/coding-agent.nix`.
- **Security**: All Grafana MCP calls are locked to read-only mode using the `--disable-write` flag (passed via `args`).

### Playwright Extension Mode (driving the already-open Chromium)
- **Mechanism**: In `--extension` mode the server opens a CDP **relay** (`ws://…/extension/<uuid>`) and spawns a Chromium (via `--executable-path` + `PLAYWRIGHT_MCP_USER_DATA_DIR`, both pointing at your real profile) to open the extension's `connect.html`, which singleton-forwards into your **already-running** Chromium (Profile 1). The installed Playwright Extension then connects back to the relay and bridges the MCP server to your real, logged-in tab. Verified working via `pw:mcp:relay` debug lines: `CDP relay server started … Establishing extension connection … Extension connection established … Playwright MCP connected`.
- **⚠️ The `PLAYWRIGHT_MCP_ISOLATED` trap (0.0.69→0.0.76 regression, root-caused & fixed 2026-07-14)**: nixpkgs' `playwright-mcp` bin is a **wrapper** that runs `if [ -z "$PLAYWRIGHT_MCP_USER_DATA_DIR" ]; then export PLAYWRIGHT_MCP_ISOLATED=1; fi`. Since 0.0.76 (playwright-core **1.61**) the browser-mode decision chain evaluates `isolated` **before** `extension` (`remoteEndpoint → cdpEndpoint → isolated → extension → persistent`), so that forced `ISOLATED=1` silently **wins over `--extension`** and launches a throwaway temp-profile browser (`/tmp/playwright_chromiumdev_profile-* --disable-extensions`, no logins) — the "opens a new browser" symptom. 0.0.69 evaluated extension first, so it was latent. **Fix (updated 2026-09-25)**: set `PLAYWRIGHT_MCP_USER_DATA_DIR` in the server `env` to the **same real profile** as `PWTEST_EXTENSION_USER_DATA_DIR` (`/home/marv/.config/chromium`) so the wrapper skips the `ISOLATED=1` export. ⚠️ The earlier workaround used a tmpfs sentinel (`/run/user/<uid>/playwright-mcp-profile`) believing it inert — **since playwright-core 1.63 it is NOT inert**: `createExtensionBrowser` passes this value to `CDPRelayServer` as the connect-page browser's `--user-data-dir`, *overriding* `PWTEST_EXTENSION_USER_DATA_DIR`, so a sentinel launches a fresh, extension-less profile → "opens a new browser with an error". Because `--executable-path` is set, the `if (userDataDir && !executablePath && …) throw "Playwright Extension not found"` guard is skipped, so it fails silently. NB: `PLAYWRIGHT_MCP_ISOLATED=0` alone does **not** work — the wrapper re-forces it to `1` because it only checks `-z USER_DATA_DIR`. The relevant `--executable-path`/connect-page bug ([playwright#40557](https://github.com/microsoft/playwright/issues/40557)) was already fixed in 0.0.73, so that flag is honored — it was not the cause here.
- **MCP versions track `nixpkgs-unstable`** via `overlays/coding-agent.nix` (the `inherit (unstable) …` block), **except `pi-coding-agent` and `playwright-mcp`, which are version-pinned** in the coding-agent repo's own `overlay.nix`. `playwright-mcp` is pinned to `0.0.80` (with its coupled playwright-core `1.63.0`) via a dedicated `nixpkgs-playwright` flake input there — because its version is tightly coupled to the bundled playwright driver and a `1.63` change silently broke extension mode (upstream is already on `1.64`). The pin is guarded by the `coding-agent-playwright-pin` check. So a `flake update` here no longer moves playwright-mcp; to move it, bump the pin in the coding-agent repo and re-test extension mode.
- **Extension install**: The Playwright Extension (Web Store id `mmlmfjhmonkocbjadbfplnigmagldckm`, currently v0.4.0) must be installed **manually from the Chrome Web Store in the active profile** (here `Profile 1`, not `Default`). `home-manager/modules/chromium.nix` declares it, but HM's `programs.chromium.extensions` only seeds a **fresh** profile — on the pre-existing profile it never installed, so install it once by hand.
- **Approval / token**: `--extension` uses **manual approval** — the connect page opens in your running Chromium once per session; no `PLAYWRIGHT_MCP_EXTENSION_TOKEN` env is configured (a *wrong* token hard-errors, worse than none). Set a token only to skip repeated approvals.
- **Lifecycle**: A killed `playwright-mcp` server is **not** auto-respawned by pi's MCP reconnect (it only refreshes cached tool metadata). To apply changed args/env, `sudo nixos-rebuild switch` (which regenerates `~/.pi/agent/mcp.json`) and **restart pi** so the server respawns from the new manifest.

### i3 workspace-layout restore on dock (stale snapshot bug, fixed 2026-09-15)
- **Physical layout**: `eDP-1` (laptop, leftmost) + `DP-1-3` (middle external) + `DP-1-4` (right external). Desired i3 mapping on dock: workspace 1 → `DP-1-3` (middle), workspace 2 → `eDP-1` (left/laptop), workspace 3 → `DP-1-4` (right) — this is the default fallback branch already coded in `hosts/coltrane/autorandr.nix`'s `move-workspaces` postswitch hook.
- **The bug**: `hosts/coltrane/lock.nix`'s `lock` script snapshots the current i3 workspace→output layout into `/run/user/1000/autorandr-ws-layout` on **every** lock (manual idle-lock included, not just suspend). If that lock fires while undocked (single output), i3 reports every workspace's output as `eDP-1` — a degenerate snapshot. `move-workspaces` always prefers a present snapshot file over its sane MIDDLE/eDP-1/RIGHT default, so the next dock event replayed the junk snapshot and dumped every workspace onto the laptop screen instead of spreading across all three monitors. Confirmed live via `journalctl -u autorandr`: a good docked snapshot (`ws1→DP-1-3, ws3→DP-1-4`) got clobbered by an all-`eDP-1` one from an intervening mobile-mode lock.
- **Fix applied**: `lock.nix` now only writes `autorandr-ws-layout`/`autorandr-visible-ws` when `xrandr --query` shows more than one connected output (i.e. actually docked); `autorandr-current-ws` (focus restore) is still always captured. Committed (158d390), built, and switched 2026-09-15 — confirmed live (xss-lock auto-restarted onto the new `lock` script on activation).
- **Separately**: the MST/monitor-drop-after-sleep saga ([[project_coltrane_mst_cleanup]] in agent memory) currently looks resolved in practice — a live check on 2026-09-15 showed all three outputs correctly enumerated and positioned after a normal resume, with `xe.enable_dc=0` + `xe.enable_psr=0` active on the kernel cmdline. **New empirical finding (user, 2026-09-16): monitors reliably come back if both external monitors are already powered on when the laptop wakes** — waking with the monitors themselves asleep/off is the case that still loses MST. Consistent with the resume-time HPD/link-relink theory: the sink needs to be powered to assert hotplug for `xe` to see it. Practical workaround: power on external monitors before waking the laptop. Not yet re-verified after a long overnight/weekend sleep with monitors powered throughout.

### Web Serial "device has been lost" (MeshCore / CP210x, root-caused 2026-09-24)
- **Symptom**: port shows in Chromium's picker, connecting fails. Two distinct causes:
- **Cause 1 — baud rate, glibc ≥ 2.42** (MeshCore app: "Failed to fetch device info … timeout"): glibc 2.42 made `B115200` equal the plain number `115200` (`0o341000`, was `0o10002`). Chromium's `ConfigurePortImpl` still does `c_cflag &= ~CBAUD; c_cflag |= B115200` and pushes it raw via `TCSETS2`, so `CBAUD` ends up `B0` and the chip **keeps its previous speed** (9600 after a fresh plug). Tell-tale after a failed session: `stty -a` shows `ispeed 9600 baud; ospeed 0 baud`. Same bug class as BlueZ `btattach` (patched Sept 2026). Explains "worked a year ago" and why it "sometimes worked" (whenever something had already set 115200). Workaround: udev pre-sets 115200; a flasher that changes baud mid-flash still breaks. Real fix: patch Chromium to use `BOTHER` + `c_ospeed` (upstream report pending).
- **Cause 2 — VMIN** (console: `Error reading from serial port: NetworkError: The device has been lost.`): the tty has `VMIN=0 VTIME=0`. Chromium's `ConfigurePortImpl` never sets `VMIN`/`VTIME` (it inherits them), and with `VMIN=0` a non-blocking `read()` returns `0` instead of `EAGAIN` — Chromium maps `0` to `DEVICE_LOST`. **pyserial** (esptool, meshcore-cli, pio monitor) always leaves `VMIN=0`, and the kernel keeps termios per tty index across close and unplug/replug until reboot. `stty sane` does not reset min/time (the earlier fix attempts never touched it). Hardware/driver/permissions were fine: a raw Python probe got a `CMD_DEVICE_QUERY` reply.
- **Fix**: the udev rule in `hosts/coltrane/configuration.nix` runs `stty 115200 min 1 time 0` on plug-in (covers both causes). After using a pyserial tool, re-plug (or run `stty -F /dev/ttyUSB0 115200 min 1 time 0`) before using Web Serial.
- **Debugging it**: `stty -F /dev/ttyUSB0 -a | grep min`; for Chromium's side, launch a throwaway `chromium --user-data-dir=$(mktemp -d) --enable-logging=stderr` and grep for `CONSOLE`.

### niri is the session (sway removed, 2026-10-19)
- `programs.niri.enable` in `hosts/coltrane/configuration.nix`. Start from tty1 with **`niri-session`** — plain `niri` leaves the systemd user manager without `WAYLAND_DISPLAY`/`NIRI_SOCKET`, so swayidle and friends end up in `start-limit-hit`. A wrapper script in `~/.local/bin/niri` maps the bare name to the session wrapper (`niri msg …` still reaches the real binary); it only wins because `home.sessionPath` puts `~/.local/bin` ahead of the system profile via `hm-session-vars.sh`, which `programs.bash.enable` sources from `~/.profile`.
- `home-manager/modules/niri/config.nix` holds every binding. **niri does not merge its default binds when a config has a `binds` block** — the upstream default set is declared explicitly, so a key that is not written there is dead. Layout is sway-like on purpose: `default-column-width 1.0`, `gaps 0`, 1px border in the sway client colours, and `Mod+Ctrl+H/J/K/L` walks across monitor edges (`focus-column-or-monitor-*`) because `Mod+Shift+H/J/K/L` already carries sway's "move window".
- The config file is built through `niri validate` (same pattern as niri-flake's `validated-config-for`), so a KDL typo fails the build, not the login.
- Output arrangement is in niri's own `output` blocks, matched by make/model/serial — that is what makes the xe/MST connector churn (DP-4/DP-5 → DP-6/DP-7 on a relink) harmless. `sway-outputs`, kanshi and the sway layer-focus patch are gone with sway; there is no workspace→output pinning (niri workspaces belong to a monitor) and no named workspaces — `Mod+1..9` is "the n-th workspace of the focused screen".
- **ssh-agent**: `programs.niri` enables gnome-keyring, which defaults `services.gnome.gcr-ssh-agent` on; its socket unit exports an *empty* agent's `SSH_AUTH_SOCK` into the systemd user env that niri-session hands every terminal, so fish never started its own agent or loaded the gopass keys. Turned off in `hosts/coltrane/configuration.nix` (keyring stays) to keep the sway-era fish-managed agent.
- **XDG autostart runs now**: `niri.service` has `Wants=xdg-desktop-autostart.target`, so `~/.config/autostart` + `/etc/xdg/autostart` are started at every login (sway, started by hand, never did). Apps can add entries through the XDG Background portal (Meshy does, by default).
- **Launcher = fuzzel** (`home-manager/modules/fuzzel.nix`, wofi removed 2026-10-20) with `launch-prefix = app2unit --`: each app runs in its own `app-niri-<entry-id>-<rand>.scope`. The portal derives a host app's id from that scope name; spawned straight from the launcher every app was "wofi" (Meshy's autostart got written as `wofi.desktop`).
- **Floating windows vs. fullscreen**: while a fullscreen window has focus, niri hides every floating window *and* refuses to focus new ones (`workspace.rs` "Don't steal focus from an active fullscreen window"). The ghostty `open-fullscreen` rule therefore buried the gpg pinentry (gopass "hung"). Fix: `open-focused true` for app-id `gcr-prompter` — focus raises the floating layer. Apply the same rule to any other dialog that must pop over a fullscreen terminal. A real `float-above-fullscreen` rule is upstream PR niri-wm/niri#4062 (unmerged).
- Ports of the old sway session: `modules/lock.nix` (swaylock + swayidle, screen off = `niri msg action power-{off,on}-monitors`) and `modules/applets.nix` (nm-applet, syncthingtray as units on `graphical-session.target`). Xwayland needs no config: niri ≥25.08 spawns `xwayland-satellite` on demand and exports `$DISPLAY`.

### dipper: mautrix bridges must restart with tuwunel (2026-10-22)
- **Symptom**: a new chat/group never gets a Matrix room or invite; bridge log shows `M_INVALID_PARAM: creator user IDs are not allowed in the users field`. Existing portals keep working.
- **Cause**: mautrix-go caches the homeserver's `/capabilities` (incl. default room version) per process. tuwunel 1.9.4 switched the default to room v12, but the bridges weren't restarted (NixOS only restarts units whose unit changed), so they still assumed v11, skipped `filterCreateRequestForV12`, and put the bot (= v12 creator) in `power_levels.users`.
- **Fix**: `hosts/dipper/matrix/default.nix` gives all four bridges `PartOf=` + `WantedBy=tuwunel.service`, so a tuwunel restart restarts them. Failed portal creations are not retried; the next message in that chat creates the room.
- Unit names ≠ option names: `services.mautrix-telegram-go` runs as `mautrix-telegram.service`.

### Theming: Catppuccin (2026-11-03)
- Flavour + accent live **once** in `modules/catppuccin.nix` (imported by `modules/home-manager`; `catppuccin.enable = features.desktop`, which on NixOS level only themes the tty console on coltrane); `home-manager/modules/catppuccin.nix` follows enable/flavour/accent, so every program with a catppuccin/nix port is themed by its module. No hex is written in this repo.
- Exceptions there: `kvantum` (solid variant, below).
- Programs **without** a port (wayle metric colours, zjstatus, niri borders, GIMP, trippy, GTK4 sidebar fix) name Catppuccin colours via `lib/palette.nix` (`ctp.hex "mauve"`), which reads `catppuccin.sources.palette.src` (the fetched source, so no per-platform IFD build). `modules/base` themes trippy only when `catppuccin.enable` is on. `home-manager/lib/statusbar.nix` stores segment colours as Catppuccin names.
- Browser websites (LibreWolf): `pkgs/catppuccin-userstyles` compiles catppuccin/userstyles (flake input) with `lessc` into the profile's `userContent.css` (no Stylus; Gecko applies `@-moz-document` there natively). Light and dark flavour are both set to the configured flavour; the remote lib `@import`s are rewritten to a local copy so the build stays offline, and a style that fails to compile fails the build. Every declaration is then made `!important` (`important.py`, tinycss2): userContent.css is a *user*-origin sheet, whose normal declarations lose to the page's own regardless of specificity (Stylus injects author CSS instead), so without it the styles only half applied (Wikipedia/GitHub kept their own colours). If a site breaks from that, exclude its style in the build. Dark Reader is blocked by policy. `userContent.css` is read only at startup: restart the browser after a switch.
- pi and Claude Code use community ports (flake inputs `catppuccin-pi`, `catppuccin-claude-code`); Claude's goes through the coding-agent module's `claude.theme` option.

- **Browser: LibreWolf** (`home-manager/modules/librewolf.nix`, the only browser module). Its policy set, default-profile prefs, userChrome/userContent and MusicBrainz script page used to live in `firefox.nix`, which was deleted in the switch; `DEFAULT_BROWSER` and the http/https handlers point at `librewolf.desktop`. LibreWolf's own defaults would wipe cookies on shutdown, spoof the UA (RFP) and keep the Widevine CDM from ever installing (`media.gmp-manager.updateEnabled`), so those are overridden in `profiles.default.settings`. Google is declared as a custom engine (`profiles.default.search`, `force = true`) because the LibreWolf build ships no search-config dump to name it by. yt-dlp has no `librewolf` browser name: `base.nix` passes `--cookies-from-browser firefox:/home/marv/.librewolf/default`.
- **The agent's browser is a *patched* LibreWolf** (`pkgs/librewolf-automation.nix`, used as `--firefoxPath` in `hosts/coltrane/coding-agent.nix`; the daily browser stays stock). Mozilla's Firefox MCP drives over WebDriver BiDi + Marionette, and both servers publish `navigator.webdriver = true` to every page — Cloudflare's Turnstile answers that by showing its checkbox and *reloading the challenge* on click, forever, so Cloudflare-protected sites were unreachable from the MCP browser (2026-11-30). The pref everyone recommends (`dom.webdriver.enabled=false`) does nothing in Firefox (verified). The package patches `updateWebdriverActiveFlag()` in `RemoteAgent.sys.mjs` and `Marionette.sys.mjs` inside `omni.ja`, guarding each patch point so a LibreWolf bump fails the build instead of silently re-leaking the flag; A/B verified on the same `--remote-debugging-port` launch (stock true / patched false). Two facts the docs get wrong, learned the hard way: `omni.ja` cannot be updated in place (its central directory comes first after a 4-byte prefix — rebuild a stored-entry zip from the unpacked tree), and a temporary content-script extension that redefines the property reaches the page only through `window.wrappedJSObject` (content scripts are sandboxed) and must use a data property, not a sandbox getter (`Permission denied` breaks the page). No profile pref in `~/.firefox-devtools-mcp` has to be weakened for this.
### Fonts & text sharpness (2026-11-03)
- **Commit Mono everywhere** (since 2026-12-07, before that JetBrains Mono): `nerd-fonts.commit-mono` from nixpkgs, plain "Nerd Font" set only -- its wide icons stay legible beside status-bar text, where the `Mono` siblings shrink them to one 7px cell, and ghostty sizes Nerd icons itself. Family name "CommitMono Nerd Font" (`CommitMono NF` is the alias). Nothing in this repo patches it: unlike JetBrains Mono, whose default `zero` is dotted and only swaps under the `zero` OpenType feature (which nothing here enables) so `pkgs/jetbrains-mono-nerd/` copied `zero.zero` over it with fontTools, Commit Mono's zero is slashed out of the box, so nothing is patched here; `pkgs/jetbrains-mono-nerd/` stays in the tree unused (`pkgs/default.nix`) in case of a switch back.
- **OTF, unlike JetBrains**: nerd-fonts ships commit-mono as OTF/CFF only (upstream ships both, nerd-fonts picks OTF), so the ttfautohint bytecode that FreeType hints for JetBrains is gone and only the CFF hinter/autohinter applies. Accepted with the switch, not worked around; if text looks softer, re-test `freetype-load-flags = …force-autohint` (it measured identical to bytecode on JetBrains: 0.369 vs 0.369) before blaming the outlines.
- **Why not Lilex anymore** (switched 2026-11-16): Lilex draws `->`/`=>` from two glyphs that FreeType hints separately and misaligns at some sizes (mishamyrt/Lilex#50, wontfix) — that is why ghostty ran `no-hinting`. Commit Mono keeps `->`/`=>` inside the grid whether or not ligatures are on, so ghostty hints again (defaults: `hinting` + light target).
- **Ligatures are opt-in, checked by shaping** (HarfBuzz, 2026-12-07): by default `->` still shapes as `hyphen`+`greater` and `==` as two `equal`s — Commit Mono has no default coding ligatures, only seamless *joins* (`::`, `||`, `...`, `<>`, `|>`, `!!` via `calt`), which rewrite each glyph's shape but keep every advance. The real ligatures live in the stylistic sets: `ss01` = `==`/`===`/`!=`/`<=`/`>=`, `ss02` = `->`/`=>` (they emit a `.liga` glyph plus `space` filler, so the cell count never changes). Both are enabled in `ghostty.nix` via `font-feature = [ "ss01" "ss02" ]` (verified parsed: `ghostty +show-config` lists both). Only ghostty gets them -- fuzzel/swaylock/GTK have no code text, and a fontconfig `FONT_FEATURES` rule would only reach Pango.
- **Measured sharpness** (share of inked pixels that are fully snapped on/off, FreeType with ghostty's flags: shape via HarfBuzz, render per glyph): at 20px hint+light 0.379 > hint+normal 0.371 > unhinted 0.359; at 14.67px 0.307 vs 0.260. `monochrome` (1-bit) is 1.000 by definition and is the only way past that ceiling — it just looks harsh. So: **hinting on plus hinted metrics**, not more hint style.
- **No Medium anymore** (the JetBrains answer, 2026-11-16, retired with the switch): at ~92 DPI a Regular stem is ~1.5px, all grey edge, and on JetBrains Mono Regular measured 0.222 vs Medium 0.259 fully-on ink at 20px — weight was the lever, not the font. That was fixed by a fontconfig rule in `gtk/default.nix` plus `font-style = Medium` in ghostty. nerd-fonts' commit-mono carries only 400 and 700, so there is nothing between Regular and Bold: both the fontconfig weight rule and ghostty's `font-style` are gone, and every app renders Regular. If Commit Mono reads too thin at 92 DPI, the options are Bold (too heavy) or a fork/patched Medium — decide with the measurement above, don't guess.
- **GTK 4** (>= 4.16) defaults to `font-rendering = automatic` (subpixel positioning, unhinted metrics) = blurry at scale 1. Fixed with `gtk-font-rendering=manual` + `gtk-hint-font-metrics=1` in `gtk-4.0/settings.ini` **and** dconf `org.gnome.desktop.interface font-rendering = manual` (the GNOME settings portal feeds GTK 4 from dconf and overrides settings.ini). Hint metrics is the big lever: it kills subpixel positioning, so cells land on whole pixels. GTK 4 is grayscale-only.
- **`hintfull` is not an upgrade**: via fontconfig/GTK it measured *worse* than the default `hintslight` at 14.67px (0.288 vs 0.307); ghostty's `light` target likewise beats `no-light`. Don't chase hint style.
- **Dead ends (tested, reverted)**: subpixel RGB via fontconfig/dconf (niri reports every output's subpixel order as `unknown`; measured LCD gain 0.423 vs 0.379 only if the stripe order is right), ghostty `freetype-load-flags = …force-autohint` (bytecode and autohinter measure identically: 0.369 vs 0.369), ghostty `alpha-blending = native` (lightens the background), 13.5pt for whole-pixel cells (no gain), FreeType stem darkening via `FREETYPE_PROPERTIES` (2026-11-16: more fully-on pixels, but the grey edge count stays the same, 2495 vs 2491 at 20px, so it only fattens; looked blurrier live, so the "fully-on ink" metric alone over-rates extra weight). Size is the one real knob: 20px (15pt) in ghostty.
- Sizes: ghostty 15pt (20px), GTK 11pt (14.67px), fuzzel 16.
- The hard ceiling is the panel: 92 DPI at scale 1 means a 20px em, i.e. 1–2px stems. HiDPI would be the real jump; no config gets past it.
- ⚠️ No `--` inside XML comments in the hand-written `fonts.conf`: fontconfig then rejects the whole file and every alias silently disappears. Check with `xmllint --noout`.

### Qt theming: Kvantum (2026-10-22)
- All Qt theming lives in `home-manager/modules/gtk/default.nix`, on the Catppuccin flavour/accent from `modules/catppuccin.nix`. Qt Widgets apps get their whole palette from **Kvantum**; the platform theme (gtk2) barely matters for colours there.
- The packaged Kvantum theme is built for Plasma: it assumes a compositor that blurs popups (`popup_blurring=true`, `reduce_window_opacity=10`), and niri has none, so dialogs were see-through. We ship a derived **`catppuccin-mocha-mauve-solid`** (those two keys off), built from `catppuccin.sources.kvantum` (the catppuccin/nix kvantum module is off) with a guard that fails if a `sed` key goes missing.
- **Qt Quick apps can't use Kvantum**: `QT_STYLE_OVERRIDE=kvantum` makes them look for a QML style called "kvantum" -> blank window (nixpkgs#333009). The qt6ct palette + `qt6ct.conf` that theming them required lived here until nheko (the only such app) was dropped; a new Qt Quick app needs that setup back, plus `QT_QPA_PLATFORMTHEME=qt6ct` in its own wrapper.

### `pkill pi` kills the audio stack
- `pkill pi` (pattern match) also kills `pipewire`/`pipewire-pulse`; use `pkill -x pi`. A Bluetooth sink that connects while wireplumber is down stays "connected" with no A2DP ("Protocol not available") until reconnected.

### IPU7 webcam (OV02C10 on Lunar Lake)
**Disabled 2026-10-21**: `hosts/coltrane/ipu7.nix` is no longer imported (file
kept). Reboot panicked twice (shutdown before 2026-09-21 boot, and 2026-10-21):
`list_del corruption` / `kernel BUG at lib/list_debug.c:62` in
`device_shutdown`, with a device-list link pointing into module memory
(`0xffffffffc…110` both times → a module-static object). The out-of-tree
`intel_ipu7_psys` + `intel_cvs` were the prime suspects; the in-tree staging
`intel_ipu7`/`intel_ipu7_isys` still autoload. If it panics again, blacklist
those two next. The SoundWire timeouts in that pstore dump come *after* the
BUG — aftermath, not cause.

The internal camera worked (`hosts/coltrane/ipu7.nix`, imported 2026-09-04 → 2026-10-21).
Hard-won facts:

- **"Black frames" was mostly a measurement artifact.** The HAL's *first* buffer
  is always flat (NV12 Y=16, U=V=128), frames 1–5 are ~Y=0, and auto-exposure
  only converges around frame ~30 (~1 s @30 fps) to a normal Y mean of ~40–70.
  Every diagnosis that captured `num-buffers=1..10` and read frame 0 concluded
  "solid black". **Always discard the first ~60 frames** before judging output:

      gst-launch-1.0 -q v4l2src device=/dev/video32 num-buffers=150 \
        ! video/x-raw,format=YUY2 ! filesink location=/tmp/f.yuy2
      # then inspect the LAST frame

- **The HAL regression ([intel/ipu7-camera-hal#52](https://github.com/intel/ipu7-camera-hal/issues/52))
  does NOT affect this unit** — tested 2026-09-04, so HAL and bins track upstream
  HEAD. The pinned last-known-good pair (HAL `e4a08b1`, bins `cead732`) and HEAD
  (`11d8aff0` / `adf55525`) were run A/B, each bind-mounted over `/etc/camera`
  inside its own mount namespace (necessary: the two ship an identical
  `ov02c10-uf.json` but a **different** `OV02C10_MSHW0550.IPU7X.bin` graph config,
  the plausible #52 culprit). Result: same picture, last-frame Y mean 92.65 vs
  92.99. The pins were only ever adopted while the AE artifact was being read as
  the bug. Note the A/B harness needs **real root** — under an unprivileged user
  namespace both HALs fail with `camera open num couldn't be 0` (userns breaks the
  HAL's shm open-counter), which looks like a HAL bug but is not.

- **Kernel side needs `intel_cvs`** (out-of-tree, `intel/vision-drivers` @ `845d6f8`,
  which includes the PR #38 protocol-1.0 probe fix). The OV02C10 sits behind the CVS
  chip `INTC10DE:00`; without the ownership handshake `ov02c10` reads reg `0x300a`
  → `-121` and never probes. Only PSYS is missing from the in-tree IPU7 driver, so
  `ipu7-drivers` builds just `intel-ipu7-psys` against the in-tree core — do **not**
  blacklist `ipu_bridge`. Healthy boot shows `Transfer of ownership success`,
  `bind ov02c10 16-0036`, `IPU psys probe done`.

- **Apps reach the camera via V4L2 on the relayd loopback `/dev/video32`, not via
  PipeWire.** cheese, Slack, Chromium and mpv all work that way. There is **no
  PipeWire camera source node**: the loopback advertises no format while idle, so
  WirePlumber creates the device but no node — portal-only clients (Firefox) likely
  still see nothing. Making relayd stream unconditionally would fix that at the cost
  of a permanently-lit camera LED; not done.

- **Two separate paths enumerate cameras, and both need handling.** GStreamer's
  `GstDeviceMonitor` (cheese and friends) walks **udev** directly and ignores
  WirePlumber entirely, so the 32 raw ISYS nodes showed up as dead `ipu7` cameras
  *ahead* of the loopback and became the default pick. Fixed by a udev rule
  (`71-ipu7-hide-isys.rules`, via `services.udev.packages`) matching
  `ENV{ID_V4L_PRODUCT}=="ipu7"` — which hits all 32 ISYS nodes and **not** the
  loopback (whose `ID_V4L_PRODUCT` is `Intel MIPI Camera`) — setting them
  root:root 0600. The `71-` prefix matters: it lands between systemd's
  `70-uaccess.rules` (tags every video4linux device) and `73-seat-late.rules`
  (grants the seat user an ACL); `services.udev.extraRules` is `99-local.rules`
  and far too late. `v4l2-relayd` runs as **root**, so icamerasrc still reaches
  the nodes. Verify with `gst-device-monitor-1.0 Video/Source` — it should list
  exactly one device.

- **⚠️ Killing a camera consumer mid-stream orphans the loopback.** The upstream
  `services.v4l2-relayd` module creates the loopback in `preStart`
  (`v4l2loopback-ctl add`) and deletes it in `postStop`. If a consumer still
  holds the node, that delete fails `EBUSY`, `set -e` aborts the script, and
  `Restart=always` then *adds a second* node — leaving an orphan at the old
  number with the same card label. Apps resolve the label to the **first** match
  and get the corpse; symptom is "camera stopped working" with relayd reporting
  `active`. Check with `ls /sys/class/video4linux/*/name | ...` for duplicate
  labels vs `cat /run/v4l2-relayd-ipu7/device`, and clear the orphan with
  `v4l2loopback-ctl delete /dev/videoN`. The module has no option to pin a
  device number.

- **WirePlumber config gotchas** (`51-ipu7-camera`): the raw ISYS nodes
  (`/dev/video0-31`) must stay hidden or they show up as bogus cameras, but the old
  blanket `hardware.video-capture = disabled` also hid the loopback device. The
  narrow rule matches `api.v4l2.cap.driver = "isys"` — the driver string is **`isys`**,
  not `intel-ipu7`. And `monitor.v4l2 = "required"` is **mandatory**: the
  `hardware.video-capture` feature only *wants* both monitors, so disabling
  `monitor.libcamera` (needed — it publishes a rival "Built-in Front Camera" that
  drives the sensor directly and fights icamerasrc) silently takes the v4l2 monitor
  down with it.

- **Camera LED latches on first stream** and only clears on `modprobe -r intel_cvs`
  (upstream `intel/vision-drivers#32`, unfixed). An `intel_cvs` mainline series is in
  flight: <https://lore.kernel.org/linux-media/20260514184431.288353-1-miguel.vadillo@intel.com/>

### Memory tuning on coltrane (zram + ZFS ARC, 2026-10-19)
- **zram works** (zstd, 100% of RAM, ~3.5x ratio) and is not the cause of lag; it only absorbs what kswapd reclaims. Sizing at 100% is right with no disk swap.
- **Settings** (`hosts/coltrane/configuration.nix`): `vm.watermark_boost_factor=0` (xe fragmentation woke kswapd, 2026-10-05), `vm.page-cluster=0` (no swap readahead on zram; was hand-set and lost on reboot until committed), and `zfs_arc_max=8 GiB` in `extraModprobeConfig` (ZFS 2.3+ defaults to all RAM but 1 GiB, and the ARC is invisible to `MemAvailable`). ARC changes need a reboot.
- **ZFS Oops / hard freeze (2026-09-22, again 2026-10-20)**: GPF in `__alloc_tagging_slab_free_hook` <- `spl_kmem_cache_free` <- `abd_free` <- `arc_*` (ARC eviction / sync). Firefox stalls first, then everything; the journal just stops, the trace is in **pstore** (`/var/lib/systemd/pstore/<id>/`, root-only). Not the kernel version (hit 7.2.6 and 6.18.57), RAM passed a night of memtest. Mitigation since 2026-10-20: `sysctl.vm.mem_profiling=0` (the bare `mem_profiling=` is an unknown param; `never` works too but logs "Failed to set sysctl parameter" because the sysctl.* param is re-applied after `never` made it read-only). If it still crashes, the corruption is in ZFS itself (cf. openzfs#19144) -- report upstream with both traces.
- **Prime suspect now: the IPU7 camera stack (2026-10-22).** A second clean memtest run of ~18 h (shutdown 2026-10-21 14:49 → boot 2026-10-22 09:00, per `last -x`) rules out RAM. The ZFS slab GPF and the `list_del` reboot panic (see IPU7 section) are both memory-corruption signatures, and every pstore dump since 2026-09-21 falls inside the window when `ipu7.nix` was imported (2026-09-04 → 2026-10-21, out-of-tree `intel_ipu7_psys` + `intel_cvs`). The older dumps (16× on 2026-04-30) are unrelated: a NULL deref in `intel_tc_port_in_tbt_alt_mode [xe]` (Type-C/dock display), not seen since. pstore dumps sit in `<id>/001/` subdirs: `sudo grep -rhm4 -E "BUG|protection fault|RIP:|list_del" /var/lib/systemd/pstore/<id>`. If neither crash recurs for ~3 weeks with `ipu7.nix` off, it was the camera; if ZFS still crashes, blacklist in-tree `intel_ipu7`/`intel_ipu7_isys`, then consider `slub_debug=FZP slab_nomerge` to catch the writer.
- **Real RAM consumers** are Firefox (~5 GiB incl. swap) and the MCP servers, which every agent session spawns its own copy of (activity-mcp ~850 MiB each). Lag cause is still unproven: check `/proc/pressure/{memory,io}` during lag. A CD rip (whipper on `/dev/sr0`) inflates I/O PSI without slowing the desktop.

### Local ollama (SYCL on the Intel Arc iGPU)
The local ollama is a hand-built SYCL container (`hosts/coltrane/ollama.nix`) driving the **Intel Arc 140V iGPU** (Lunar Lake) via Level Zero — there is no discrete GPU. Hard-won facts:

- **Shared memory, gated by *free* RAM.** The iGPU has no VRAM; it carves from the 30 GiB system DDR5. Its offload budget is decided **at model load time** from *genuinely-free* RAM (`MemFree`), **not** Linux "available" (which counts reclaimable cache the driver won't touch). During normal desktop use free RAM is ~3–7 GiB.
- **Flash attention is the lever that makes a 12B fit.** `OLLAMA_FLASH_ATTENTION=1` drops gemma4:12b's full-offload requirement from ~9.9 GiB to ~8.5 GiB (removes the V-cache padding a non-FA load adds) and, given enough free RAM, gets **49/49 layers = 100% GPU**. Verified safe on this SYCL build — output is valid. Without it, or under RAM pressure, the model partially spills to CPU (the "why is it on CPU" symptom — it's circumstantial, not a hard limit).
- **Context is a server env, not a client setting.** pi talks to ollama over the OpenAI-compat `/v1` endpoint, which has **no `num_ctx` field**, so pi's `contextWindow` is only pi's own prompt budget — it is *not* sent to the server. The real window is `OLLAMA_CONTEXT_LENGTH` in `ollama.nix` (pinned to 32768); keep pi's `contextWindow` equal to it or pi over-packs and the server silently truncates (`n_keep=4`).
- **`gemma4:*` are reasoning models.** Modelfile has `RENDERER gemma4` + `PARSER gemma4` and a thinking channel; a too-small `num_predict` returns **empty `content`** because generation ends while still in the thinking channel (not a bug). pi's model entry must set `reasoning = true`. For fast interactive local use, send `think:false`.
- **`nixos-rebuild switch` *does* auto-restart the `systemd.user` ollama service here** (the container is recreated with new `-e` env). No manual `systemctl --user restart` needed — contrary to the usual user-service caveat.

## 🗺 Hosts

The hosts defined in this repo (`hosts/`):

- `abed`
- `coltrane` — runs the pi agent and its MCP servers (configured in `hosts/coltrane/coding-agent.nix`), including the read-only Grafana MCP.
- `dipper`
- `phil`

> Note: any telemetry/hosts referenced by the Grafana MCP live outside this repo (the MCP's URL/token are sops secrets, not stored here).

## ⚙️ Operational Guide

### Basic Commands
- **Rebuild & Switch**: `sudo nixos-rebuild switch`
- **Verify Flake**: `nix flake check`
- **Build a host's system closure (no sudo needed)**: `marv` is in `trusted-users`, so build the toplevel directly instead of `nixos-rebuild` (which needs a sudo password / TTY): `nix build .#nixosConfigurations.<host>.config.system.build.toplevel --no-link --print-out-paths` (e.g. `.#coltrane`). This validates eval + builds the full closure (and home-manager generation) without switching. Add `--dry-run` to just check eval + plan.
- **Format before committing**: Run `nix fmt` before any commit. The pre-commit hook runs `nixfmt` and will reject (and reformat) staged `.nix` files; formatting up front avoids the abort-re-stage loop. Note: the hook fails the commit if any staged file is also dirty with unstaged changes, so format and stage the whole file before committing.

### Tooling Checklist
The agent has the following MCPs configured:
- `nixos`: For NixOS/Home Manager queries.
- `git`: For local repository operations.
- `grafana`: (Wrapped) For telemetry and logs.
- `context7`: For up-to-date library documentation.
- `sequential-thinking`: For structured problem-solving.
- `playwright`: Drives already-open Chromium tabs via the Playwright browser extension (extension mode). Requires `--executable-path` + `PWTEST_EXTENSION_USER_DATA_DIR` **and** `PLAYWRIGHT_MCP_USER_DATA_DIR`, **both set to the real profile** (`/home/marv/.config/chromium`) — the latter defeats the nixpkgs wrapper's forced `PLAYWRIGHT_MCP_ISOLATED=1` **and** is used as the connect-page browser's user-data-dir, so a throwaway value opens an extension-less browser (see the **Playwright Extension Mode** section).
- `memory`: Persistent knowledge-graph memory at `~/.pi/agent/memory.jsonl`.
- `paperless`: Paperless-NGX document management against the local instance (`http://127.0.0.1:28981`). [baruchiro/paperless-mcp](https://github.com/baruchiro/paperless-mcp) (the maintained one, 150★+), not in nixpkgs, so built in `pkgs/paperless-mcp` (`buildNpmPackage`, node 24) and wired as a raw `extra` entry in `hosts/coltrane/coding-agent.nix`. Token: marv-owned sops copy of `paperless-api-token` (`mcp-paperless-token`, `key =` override) via `PAPERLESS_API_KEY_FILE`. **Write-capable** — upstream has no read-only switch, so it can delete documents/tags/correspondents; `PAPERLESS_MCP_UPLOAD_PATHS` confines `file_path` uploads to `/var/lib/paperless/consume`.
- `rea`: [morluto/rea](https://github.com/morluto/rea) reverse-engineering MCP (255 tools), nixpkgs `pkgs.unstable.rea` as an `extra` entry, not upstream's `npx rea-agents setup` (which edits `~/.claude.json`). pi-mcp-adapter starts servers lazily (on first call, stopped after 10 idle min, so rea's in-memory session/Evidence is lost after a pause); Claude Code spawns every server per session but defers the tools. Engines come in through the entry's `env`, as absolute paths (rea never searches `PATH` for them): `GHIDRA_INSTALL_DIR` = `pkgs.unstable.ghidra`'s `lib/ghidra` plus `JAVA_HOME` = `jdk25.home` (the JDK nixpkgs builds ghidra with; `lib/ghidra` has no java, so without it the doctor fails `spawn java ENOENT`), unblob, binwalk, tshark, and every `REA_*_PRLIMIT_COMMAND` pointed at util-linux (rea defaults to `/usr/bin/prlimit`, absent on NixOS). Check with `rea doctor --provider ghidra --json` under that env. Android: apktool, adb (`android-tools`) and `pkgs/jadx-headless-mcp` (upstream's prebuilt JAR). That package has **no `nix-update` hook on purpose**: rea hardcodes the SHA-256 of the exact JAR it verified (0.7.1) and rejects any other, so its version follows rea, not upstream; `rea doctor --provider jadx --json` names the wanted version. Not wired: wasm (nixpkgs wabt 1.0.41 vs. tested 1.0.42).
- `postgres-hemingway-barletta`: Read-only access to **barletta's `hemingway` DB** via `crystaldba/postgres-mcp` over a lifecycle-bound SSH **Unix-socket** forward (see **Postgres MCP** below). Keyed by tech+DB+host (the key prefixes every tool name), mirroring the two `grafana-*` instances.

### Postgres MCP (barletta, read-only)
- **Package**: `crystaldba/postgres-mcp` ("Postgres MCP Pro", ~3k★) — the popular, maintained one, **not** the archived MCP-monorepo server (whose "read-only" ran `DROP SCHEMA`). Not in nixpkgs, so built from source in `pkgs/postgres-mcp.nix` and wired into `overlays/coding-agent.nix` via `callPackage`. Every runtime dep is already in nixpkgs-unstable, so plain `buildPythonApplication` resolves it — no uv2nix/lockfile needed; only `pglast`'s `==7.11` pin is relaxed (nixpkgs has 7.13).
- **Transport to barletta**: barletta's postgres isn't exposed on the network. A `writeShellApplication` wrapper (`postgresHemingwayBarletta` in `hosts/coltrane/coding-agent.nix`) forwards barletta's postgres **Unix socket** (`/run/postgresql/.s.PGSQL.5432`) into a per-instance `mktemp -d` dir **bound to the MCP's lifetime** (`ssh -f -N -M` control master; EXIT trap runs `ssh -O exit` and `rm -rf`s the socket dir), then runs `postgres-mcp --access-mode restricted` against `host=$SOCKDIR` in the **foreground**. It's spawned by pi/Claude so it inherits the agent's SSH keychain env (a `systemd.user` unit would not see `SSH_AUTH_SOCK`).
- **⚠️ One socket dir per instance (concurrency)**: pi and Claude **share** `~/.pi/agent/mcp.json`, so both spawn this wrapper simultaneously. An earlier design forwarded a **fixed TCP port (5433)** — only one client can bind it; the second's `ssh -L` hit `ExitOnForwardFailure`, `set -e` aborted the wrapper, `postgres-mcp` never started, and that client died with **`-32000` Connection closed**. Fix: a fresh `mktemp -d` socket dir per launch, so instances never collide (each `EXIT` trap tears down only its own tunnel — deliberately **not** a shared/reference-counted tunnel, which would couple lifecycles). Verified: two concurrent `initialize` handshakes both succeed.
- **⚠️ The stdin `-32000` gotcha**: the MCP server MUST run in the **foreground**, not backgrounded (`&`). A backgrounded job in a non-interactive shell has stdin redirected to `/dev/null` (POSIX async-list rule), so the server never receives the client's `initialize` over stdio and the client fails with JSON-RPC `-32000`. It is deliberately not `exec`'d so the EXIT trap still tears the tunnel down and removes the socket dir.
- **No role / password / sops secret**: barletta's `pg_hba` has `local all all trust`, so connecting over the forwarded Unix socket needs no password — the connection string (`postgresql://postgres@/hemingway?host=$SOCKDIR`) is non-secret and inlined. The Unix socket also sidesteps the old TCP IPv4/IPv6 gotcha (barletta resolved `localhost` → `::1`, missing the IPv4 trust rule).
- **`postgres` superuser, not `readonly`**: the `readonly` role has **no data grants** on this instance and can't be fixed here — barletta's hemingway DB is a **read-only replica** (secondary of gerwer, `pg_is_in_recovery()=t`), so `GRANT`s can't run on it (they'd have to happen on the primary). The socket's `local all all trust` grants the whole cluster as any role, so the wrapper takes `postgres` (superuser) for full read access. DB `hemingway` is required in the DSN: it holds the device data (`public.recordings`) and postgres has no cross-DB queries — the `postgres` maintenance DB can't see it.
- **⚠️ Replica read-conflict**: long/full-scan reads on the standby may fail with `canceling statement due to conflict with recovery` (a WAL-replay conflict, tuned by barletta's `max_standby_streaming_delay` / `hot_standby_feedback` — a knob in the **infrastructure** repo, not here). Affects any read client on the replica; prefer bounded queries (`LIMIT`, indexed lookups).
- **Read-only** is enforced twice: the physical read-only replica **and** `--access-mode restricted` (pglast SQL-parse rejection).
- **No mcp-registry entry**: the host supplies `bin`/`command` directly (the tunnel wrapper is host-specific glue, not a generic package); `resolveServer` still runs it through `mkSecretWrapper` (a no-op here since there's no `*_FILE` env).

## 📝 Guidelines for the Agent
1. **Secret Handling**: NEVER hardcode secrets. Always use the `sops-nix` pattern.
2. **Grafana MCP**: the `grafana` MCP is locked read-only (`--disable-write`); use it for telemetry/log queries. Its URL and token come from sops secrets, not this file.
3. **Destructive operations are proposed, never performed**: deletions and other irreversible actions (paperless `delete_*`, `DELETE`/`DROP`, `rm -rf`, force-push, `nix-collect-garbage -d`, `mkfs`) are named and left for the user to run. The full rule lives in the `soulExtra` in `hosts/coltrane/coding-agent.nix`, so it reaches both pi and Claude.
4. **Persistence**: Update this `CLAUDE.md` file whenever a significant architectural decision is made, a new workaround is discovered, or system changes are implemented.
5. **End-of-Session Update**: At the end of every session where changes are made, the agent MUST summarize the work and update `CLAUDE.md` to keep the project memory current.

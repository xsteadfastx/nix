{
  inputs,
  config,
  lib,
  pkgs,
  ...
}:
{
  codingAgent = {
    enable = true;

    # Per-host soul layer: appended to the module's shared default soul
    # (modules/coding-agent/soul.md) and written to both ~/.pi/agent/AGENTS.md
    # and ~/.claude/CLAUDE.md. This is the machine-wide context that used to
    # live by hand in ~/.claude/CLAUDE.md.
    soulExtra = ''
      ## Hard rules (non-negotiable)

      - **Commit messages follow Conventional Commits** (conventionalcommits.org,
        v1.0.0): `<type>[optional scope]: <description>`, e.g. `feat:`, `fix:`,
        `docs:`, `chore:`, `refactor:`, `test:`, `build:`, `ci:`, `perf:`,
        `style:`. Add a body/footer when useful and `BREAKING CHANGE:` for
        breaking changes. Every commit you write must conform.
      - **NEVER use `git commit --no-verify`** (or any flag that skips pre-commit
        hooks: `--no-verify`, `-n`, `--no-gpg-sign`-style bypasses, `git push
        --no-verify`, `HUSKY=0`, etc.). Pre-commit hooks exist for a reason; if a
        hook fails, fix the root cause or surface it to the user — never bypass.
        This is absolute; do not rationalize "just this once".
      - **NEVER `git push` yourself.** You may commit locally (never bypassing
        hooks), but never push to any remote — never `git push`, never open a PR
        or trigger a push on the user's behalf. The user alone decides what
        leaves the machine. If you think a push is needed, surface it and let
        the user run it.
      - **NEVER deploy for yourself.** You may build, test, and prepare a
        deployment, but never run the deploy itself — no `nixos-rebuild switch`,
        no `kubectl apply`, no `docker push`/`docker compose up`, no `terraform
        apply`, no `colmena apply`, no `systemctl restart` of a service, no
        production mutation of any kind. The user alone decides when and how something goes live. If a
        deploy is needed, surface it and let the user run it.
      - **NEVER destroy data for yourself.** Deletion and anything else
        irreversible is *proposed*, never performed: deleting documents,
        correspondents, tags, document types, notes or mail rules in paperless
        (the `delete_*` MCP tools), `DELETE`/`DROP`/`TRUNCATE` on any database,
        `rm -rf`, `git push --force`, `nix-collect-garbage -d` (it deletes every
        non-current generation), removing a nix profile, `mkfs`/`wipefs`/`disko`
        on a disk, `docker volume rm`, `kubectl delete`. Say what would be lost,
        name the exact command or tool call, and stop — an explicit yes in this
        conversation is the only thing that turns a proposal into an action.
      - **Tidying up is not a deletion instruction.** "Clean this up", "get rid of
        the duplicates" and "that looks wrong" all mean *report and propose*.
        Prefer the reversible/reversible-looking operation every time — e.g. a
        paperless `remove_tag` on specific documents over the system-wide
        `delete_tag`, an archive/rename over an `rm` — and if only the destructive
        one exists, ask first.

      ## YouTrack — referencing tickets from commits

      Tickets live in YouTrack (`youtrack.service.wobcom.de`). Its VCS
      integration reads pushed commit messages, so a ticket only shows the work
      when the commit names it.

      - **Always reference the ticket when there is one.** If the work came
        from a ticket, or the user named one anywhere in the conversation, every
        commit carrying that work names it — a ticket whose commits are missing
        is one nobody can reconstruct later. Never invent an ID: no ticket
        known, no reference, and ask if you suspect one exists.
      - **Link only:** `^IoT-224` on its own line in the body, with nothing
        after it. The caret is what YouTrack matches; with no command following
        it the reference is inert. A bare ID in a `Refs IoT-224` trailer does
        *not* appear under the ticket's VCS changes — observed on SMLOR-87,
        whose project is mapped.
      - **Link and apply a command:** `^IoT-224 Fixed`. The caret flags an ID
        that is followed by a command; everything after the ID on that line is
        parsed as the command, and a command may not wrap to the next line.
      - **Use `^`, never `#`.** YouTrack treats them as equivalent, but `git
        commit` through an editor runs `--cleanup=strip` and silently deletes
        every line starting with `#`. Under `-F`/`-m` (`cleanup=whitespace`) it
        survives, so a `#` form appears to work right up until someone commits
        interactively and the reference disappears without a word.
      - **Write the key the way YouTrack prints it** — `IoT-224`, matching the
        history, not `IOT-224`.
      - **Never apply a command the user did not ask for.** `Refs` is inert;
        `Fixed` or a state change mutates the ticket for the whole team the
        moment the commit is pushed. Reference the ticket and leave the
        transition to the user unless they said to close it.
      - If a ticket you referenced does not show the commit, the project is
        probably not mapped to that repo in YouTrack's VCS settings — say so
        rather than rewording the trailer.

      ## Playwright MCP — driving the already-open Chromium

      The `playwright` MCP server on this machine runs in **extension mode** and
      drives your already-open Chromium (**Profile 1**), reusing your logged-in
      sessions. The configuration is defined and explained in
      `~/nix/hosts/coltrane/coding-agent.nix` (see `~/nix/CLAUDE.md` →
      "Playwright Extension Mode" for the full reasoning/troubleshooting).

      Operational rules when using `playwright` tools:

      - **First browser call of a session**: the server opens the extension's
        `connect.html` in your *running* Chromium (via `--executable-path` +
        `PWTEST_EXTENSION_USER_DATA_DIR` singleton-forwarding), and the installed
        Playwright Extension bridges the MCP server to your logged-in tab.
        **Approve the connect page** once per session; subsequent calls reuse the
        connection.
      - **"Opens a new browser with an error" (playwright-core ≥1.63 regression,
        root-caused & fixed 2026-09-25):** the nixpkgs `playwright-mcp` wrapper
        forces `PLAYWRIGHT_MCP_ISOLATED=1` unless `PLAYWRIGHT_MCP_USER_DATA_DIR`
        is set (`isolated` is evaluated *before* `extension`, silently disabling
        extension mode). The old workaround set that var to a throwaway tmpfs
        sentinel — **but since playwright-core 1.63 it is no longer inert**: the
        value is also passed to `createExtensionBrowser` as the connect-page
        browser's `--user-data-dir`, *overriding* `PWTEST_EXTENSION_USER_DATA_DIR`,
        so the sentinel launches a fresh, extension-less profile. **Fix**: set
        `PLAYWRIGHT_MCP_USER_DATA_DIR` to the **same real profile** as
        `PWTEST_EXTENSION_USER_DATA_DIR` (`/home/marv/.config/chromium`) —
        non-empty (defeats the forced `ISOLATED=1`) *and* correct (the connect
        page opens in your logged-in Profile 1). NB: with `--executable-path` set,
        the "Extension not found" guard is skipped, so the failure is silent. This
        is set in the `coding-agent` module (`modules/coding-agent/core.nix`), not
        here. See `~/nix/CLAUDE.md` → "Playwright Extension Mode". After editing:
        `sudo nixos-rebuild switch`, then **restart pi** — a lazy MCP reconnect
        does *not* respawn the server with new env.
      - **Extension must be installed in Profile 1** (Web Store id
        `mmlmfjhmonkocbjadbfplnigmagldckm`). Home Manager's
        `programs.chromium.extensions` only seeds a *fresh* profile, so on the
        pre-existing profile it must be installed once by hand from the Chrome Web
        Store.
      - **No "accept all tokens" mode.** Extension mode does a strict equality
        check on a per-profile `PLAYWRIGHT_MCP_EXTENSION_TOKEN`; we use **manual
        approval** (no token configured). Sending a *wrong* token hard-errors —
        worse than sending none.
      - **A killed `playwright-mcp` process is not auto-respawned** by pi's MCP
        reconnect (it only refreshes cached tool metadata). Restart pi to get a
        fresh server.

      ### Driving framed/JS-heavy apps
      The a11y `browser_snapshot` does not cross `<frame>`/`<iframe>` boundaries.
      For framed apps (e.g. legacy enterprise portals), use `browser_evaluate` to
      read `frame[name=...].contentDocument` (same-origin) and drive the frame's
      DOM directly — enumerate frames, read their rows/inputs, and set field values
      with `input`/`change` events before triggering the page's save handler.

      ## Documentation freshness

      - **If a change alters observable behavior, update its docs in the same
        change** — README, module docs, anything that describes it. A stale
        README is a second bug; it lies to the next reader. Before finishing,
        re-check the README's relevant section against your diff.
      - **Pure-internal change (no behavior change)?** Name it in the commit
        body instead of touching docs.
    '';

    # Auto-discover models from the live ollama servers on every pi/claude
    # launch (context windows, reasoning, vision are derived from the API,
    # not hand-maintained). The local server caps context at 32768 (its
    # OLLAMA_CONTEXT_LENGTH); wobcom serves full native context.
    #
    # wobcom moved behind nginx (TLS on 443, 11434 closed) and now requires an
    # API bearer token — request one from V_Team AI-Innovation and store it as
    # `ollama-wobcom-token` in sops. The key is `!cat <secret path>`: the
    # module's refresh sends it on discovery and writes that same `!command`
    # into models.json, where pi resolves it at request time. A literal token
    # would land in /nix/store and in `ps` (the wrapper passes servers as an
    # argv).
    ollamaServers = [
      {
        name = "ollama-local";
        baseUrl = "http://127.0.0.1:11434/v1";
        apiKey = "ollama";
      }
      {
        name = "ollama-wobcom";
        baseUrl = "https://ollama.service.wobcom.de/v1";
        apiKey = "!cat ${config.sops.secrets."ollama-wobcom-token".path}";
      }
    ];
    settings = {
      autoCompactionEnabled = true;
      defaultProvider = "ollama-wobcom";
      defaultModel = "gemma4:31b";
      theme = config.codingAgent.theme.name;
    };

    # Catppuccin ports for both agents (flake inputs catppuccin-pi /
    # catppuccin-claude-code), following the repo's flavour and accent.
    theme =
      with config.catppuccin;
      lib.importJSON "${inputs.catppuccin-pi}/themes/catppuccin-${flavor}-${accent}.json";
    claude.theme = "${inputs.catppuccin-claude-code}/themes/catppuccin-${config.catppuccin.flavor}.json";

    # MCP servers. A bare entry is enough for non-secret servers: the module's
    # registry resolves `bin` and `command` from pkgs. Grafana needs its sops
    # secrets injected — any `*_FILE` env var is auto-translated into the real
    # var (suffix stripped) at exec time (modules/coding-agent/wrapper.nix).
    # Calls are locked read-only via `--disable-write`.
    # MCP servers via the declarative catalog. `git`, `nixos`, `context7` and
    # `sequential-thinking` are enabled by default (non-secret, hardware-
    # agnostic), so they need no entry here. Secret-bound and infra servers are
    # enabled explicitly below; grafana/confluence/youtrack/hemingway are bespoke
    # and stay as raw `extra` entries.
    mcpServers = {
      github = {
        enable = true;
        tokenFile = config.sops.secrets."gh-token".path;
      };
      playwright = {
        enable = true;
        chromePath = "/home/marv/.nix-profile/bin/chromium";
        userDataDir = "/home/marv/.config/chromium";
      };
      # Mozilla's own Firefox MCP. Without --connect-existing it launches its own
      # Firefox and drives it over WebDriver BiDi + Marionette; Playwright cannot
      # drive Firefox at all (its attach paths are CDP, and CDP was removed from
      # Firefox in 141, so Firefox only speaks BiDi there).
      #
      # It deliberately does NOT attach to the daily Firefox: Marionette sets
      # navigator.webdriver = true on every page and Mozilla's README warns that
      # this "can trigger bot detection on sites protected by Cloudflare, Akamai,
      # etc." (2026-10-05: Cloudflare `cf-mitigated: challenge` loops ending in a
      # block on slapmagazine.com). So the daily driver stays clean
      # (home-manager/modules/librewolf.nix: plain pkgs.librewolf, no wrapper flags)
      # and the agent gets its own browser. --profilePath keeps that browser
      # persistent instead of a fresh temp profile per session. The MCP never uses
      # the path directly: it appends `firefox_devtools_mcp_profile/` (and warns if
      # the parent looks like a real Firefox profile), so the real profile is
      # ~/.firefox-devtools-mcp/firefox_devtools_mcp_profile/ -- and the logins the
      # agent needs survive across sessions. (0.9.9 has no --auto-profile yet.)
      #
      # Security: Marionette and BiDi listen unauthenticated on localhost, so
      # while this window runs, anything local can drive it and read its sessions.
      # That is exactly why it is a separate profile -- it holds only the logins
      # given to it there, never the daily ones (Mozilla's SECURITY.md).
      extra.firefox = {
        # nixpkgs-unstable only: not in the pinned 26.05 stable tree.
        bin = pkgs.unstable.firefox-devtools-mcp;
        command = "firefox-devtools-mcp";
        # No --marionette-port: 2828 is Firefox's own default (greprefs
        # marionette.port). --enable-script: evaluate_script, without which framed
        # legacy apps (primion) are opaque -- the snapshot does not descend into
        # <frame>s. --firefoxPath: the daily browser is LibreWolf
        # (home-manager/modules/librewolf.nix), and geckodriver happily drives it
        # -- but only the *unwrapped* binary. Its validity check looks for
        # `application.ini` next to the executable (strings(1) on geckodriver:
        # "application.ini", "is not a Firefox executable"), so both
        # `pkgs.librewolf/bin/librewolf` and `pkgs.firefox/bin/firefox` are
        # rejected -- they are nix wrapper *scripts* in a bin/ dir with no such
        # file. The unwrapped tree has one, and geckodriver does not care that it
        # says Name=LibreWolf (verified 2026-11-06, MCP list_pages => about:blank).
        args = [
          "--enable-script"
          "--firefoxPath"
          "${pkgs.librewolf-automation}/lib/librewolf/librewolf"
          "--profilePath"
          "/home/marv/.firefox-devtools-mcp"
        ];
        # nixpkgs' claude-code wrapper prefixes LD_LIBRARY_PATH with an alsa-lib
        # built against a newer glibc (2.44) than librewolf-unwrapped (2.42). The
        # MCP server inherits it, libxul pulls that libasound in and dies with
        # "GLIBC_2.43 not found ... Couldn't load XPCOM" -- surfacing as "process
        # closed with status 127" under Claude Code only (pi, started from fish,
        # never had the prefix; 2026-11-12). Empty = whatever the RPATH says.
        env.LD_LIBRARY_PATH = "";
        # navigator.webdriver: the one thing that makes Cloudflare unusable
        # from this browser (2026-11-30). Both remote servers publish the flag
        # through updateWebdriverActiveFlag() in omni.ja, so the pref people
        # suggest (dom.webdriver.enabled=false) does nothing -- verified. The
        # package patches the two modules at build time, with a guard that fails
        # the build if upstream moves the code, and was verified A/B: same
        # --remote-debugging-port launch, stock reports true, patched reports
        # false. Only this package is patched; the daily browser
        # (home-manager/modules/librewolf.nix) stays stock, and no profile pref
        # in ~/.firefox-devtools-mcp has to be weakened for it.
        # Why it matters: Turnstile shows the checkbox and, on click, reloads the
        # challenge forever instead of solving it -- so Cloudflare-protected
        # sites are simply unreachable from this browser.
      };
      memory = {
        enable = true;
        # Absolute (fs.writeFile doesn't mkdir/expand ~).
        filePath = "/home/marv/.pi/agent/memory.jsonl";
      };
      # Self-ingesting session memory: indexes pi+claude transcripts, serves
      # search_memories/store_memory/refresh to both agents via the shared mcp.json.
      # embedUrl = local ollama for semantic recall (falls back to hashed embedder
      # if unreachable). dataDir/sessionsPaths use the module defaults (upstream
      # activity-mcp now expands `~` and ingests async, so they're safe).
      activity = {
        enable = true;
        # Semantic recall via local ollama (nomic-embed-text; hardcoded model) —
        # always reachable, no network hop. Falls back to hashed embedder if down.
        embedUrl = "http://127.0.0.1:11434/v1";
      };
      sshPostgres = {
        "hemingway-barletta" = {
          enable = true;
          host = "barletta";
          db = "hemingway";
        };
        "chirpas-kirchart" = {
          enable = true;
          host = "kirchart";
          db = "chirpas";
        };
        "chirpns-kirchart" = {
          enable = true;
          host = "kirchart";
          db = "chirpns";
        };
      };
      sshRedis.kirchart = {
        enable = true;
        host = "kirchart";
      };
      # Hemingway MCP: in-process /mcp on the deployed API (StreamableHTTP,
      # behind Caddy basic_auth). httpBasic builds the Basic auth header via
      # mcp-proxy; the var names match hemingway's existing env so mcp.json is
      # unchanged.
      httpBasic.hemingway = {
        enable = true;
        urlFile = config.sops.secrets."mcp-hemingway-url".path;
        usernameFile = config.sops.secrets."mcp-hemingway-username".path;
        passwordFile = config.sops.secrets."mcp-hemingway-password".path;
        command = "hemingway-mcp";
        urlVar = "HEMINGWAY_SERVICES_API";
        userVar = "HEMINGWAY_MCP_USERNAME";
        passVar = "HEMINGWAY_MCP_PASSWORD";
        urlSuffix = "/mcp";
      };

      # HTTP token/PAT servers (bearer auth, distinct from hemingway's basic
      # auth). The registry maps the catalog name to bin/command; only args +
      # env differ per host. secretEnv carries the *_FILE sops paths (auto-\
      # injected by the secret wrapper); extraEnv holds plain env (GRAFANA_ORG_ID).
      httpToken = {
        grafana-viz-mon = {
          enable = true;
          args = [
            "--disable-write"
            "-debug"
          ];
          secretEnv = {
            GRAFANA_URL_FILE = config.sops.secrets."mcp-grafana-url".path;
            GRAFANA_SERVICE_ACCOUNT_TOKEN_FILE = config.sops.secrets."mcp-grafana-token".path;
          };
          extraEnv.GRAFANA_ORG_ID = "1";
        };
        grafana-viz = {
          enable = true;
          # args = [ "--disable-write" ];
          secretEnv = {
            GRAFANA_URL_FILE = config.sops.secrets."mcp-grafana-viz-url".path;
            GRAFANA_SERVICE_ACCOUNT_TOKEN_FILE = config.sops.secrets."mcp-grafana-viz-token".path;
          };
          extraEnv.GRAFANA_ORG_ID = "1";
        };
        # Confluence Data Center, read-only via PAT.
        confluence = {
          enable = true;
          args = [ "--read-only" ];
          secretEnv = {
            CONFLUENCE_URL_FILE = config.sops.secrets."mcp-confluence-url".path;
            CONFLUENCE_PERSONAL_TOKEN_FILE = config.sops.secrets."mcp-confluence-token".path;
          };
        };
        # YouTrack remote MCP over StreamableHTTP, Bearer token via mcp-proxy.
        # The endpoint rides as $YOUTRACK_URL, expanded by the secret wrapper
        # after it injects YOUTRACK_URL_FILE. That shape was broken for a day
        # (2026-11-20): youtrack and gitlab both run mcp-proxy, the wrapper is
        # named after the binary, so only one of the two scripts survived and
        # YOUTRACK_URL was never set -- mcp-proxy exited "Either a command_or_url
        # ... must be provided" and the server vanished silently. Fixed upstream
        # in coding-agent 800da6c (wrappers inject every declared `*_FILE` key),
        # so this works as long as that fix is in the pinned input.
        youtrack = {
          enable = true;
          args = [
            "--transport"
            "streamablehttp"
            "$YOUTRACK_URL"
          ];
          secretEnv = {
            YOUTRACK_URL_FILE = config.sops.secrets."mcp-youtrack-url".path;
            API_ACCESS_TOKEN_FILE = config.sops.secrets."mcp-youtrack-token".path;
          };
        };
        # GitLab's official MCP server: the instance serves it itself at
        # /api/v4/mcp (StreamableHTTP, GitLab 18.x+, and an instance admin must
        # allow MCP access), so this is the youtrack shape -- mcp-proxy bridges
        # the remote endpoint to stdio and the fine-grained PAT rides as
        # API_ACCESS_TOKEN via the *_FILE secret wrapper. The PAT needs the
        # "MCP" tool + Execute (legacy PATs get 403 insufficient_scope) *and*
        # read permissions on the resources the tools touch: every tool call is
        # an ordinary API request, so a token holding only execute_mcp_tool
        # connects fine but then fails per tool with insufficient_granular_scope
        # (GraphQL-backed tools happen to pass, REST-backed ones do not).
        # Deliberately not the native `url` + OAuth entry: that signs in per
        # client, and pi and claude share this one mcp.json.
        gitlab = {
          enable = true;
          args = [
            "--transport"
            "streamablehttp"
            "https://git.wobcom.de/api/v4/mcp"
          ];
          secretEnv.API_ACCESS_TOKEN_FILE = config.sops.secrets."mcp-gitlab-token".path;
        };
      };

      # NetBox MCP (netboxlabs/netbox-mcp-server): read-only REST API. URL is a
      # sops secret, so inject via NETBOX_URL_FILE (secret wrapper strips _FILE).
      netbox = {
        enable = true;
        tokenFile = config.sops.secrets."mcp-netbox-token".path;
        extraEnv.NETBOX_URL_FILE = config.sops.secrets."mcp-netbox-url".path;
      };

      # Paperless-NGX MCP (baruchiro/paperless-mcp, packaged in pkgs/paperless-mcp).
      # Talks to the local instance over loopback; PAPERLESS_PUBLIC_URL only makes
      # the document links it prints clickable. The API token arrives through the
      # *_FILE secret wrapper (PAPERLESS_API_KEY_FILE -> PAPERLESS_API_KEY) from a
      # marv-owned sops copy of paperless-api-token. PAPERLESS_MCP_UPLOAD_PATHS
      # confines `file_path` uploads to the consume dir instead of /etc/shadow.
      # Note: upstream has no read-only switch -- this server can delete documents,
      # tags and correspondents.
      extra.paperless = {
        bin = pkgs.paperless-mcp;
        command = "paperless-mcp";
        env = {
          PAPERLESS_URL = "http://127.0.0.1:28981";
          PAPERLESS_PUBLIC_URL = "https://paperless.local";
          PAPERLESS_MCP_UPLOAD_PATHS = "/var/lib/paperless/consume";
          PAPERLESS_API_KEY_FILE = config.sops.secrets."mcp-paperless-token".path;
        };
      };

      # REA (morluto/rea): reverse engineering of binaries, JS/Electron, .NET and
      # websites. nixpkgs `rea` instead of upstream's `npx rea-agents setup`, which
      # would hand-edit ~/.claude.json. 255 tools: pi only starts it on first call
      # (pi-mcp-adapter, lazy), Claude Code spawns it per session (~100 MiB idle)
      # but defers its tools behind ToolSearch. No native engine configured, so
      # binary decompilation reports provider_unavailable until GHIDRA_INSTALL_DIR
      # is set.
      extra.rea = {
        # nixpkgs-unstable only: not in the pinned 26.05 stable tree.
        bin = pkgs.unstable.rea;
        command = "rea";
        # Global server flag. `rea mcp` serves the same tools over a pipe and
        # only prints help when started from a terminal.
        args = [ "--mcp" ];
        # Analysis engines. rea only finds tools through these absolute paths;
        # its prlimit default is /usr/bin/prlimit, which NixOS lacks.
        env =
          let
            prlimit = "${pkgs.util-linux}/bin/prlimit";
          in
          {
            GHIDRA_INSTALL_DIR = "${pkgs.unstable.ghidra}/lib/ghidra";
            # The JDK nixpkgs builds ghidra with; lib/ghidra has no java of its own.
            JAVA_HOME = pkgs.unstable.jdk25.home;
            REA_UNBLOB_COMMAND = lib.getExe pkgs.unstable.unblob;
            REA_BINWALK_COMMAND = lib.getExe pkgs.unstable.binwalk;
            REA_TSHARK_COMMAND = "${pkgs.unstable.wireshark-cli}/bin/tshark";
            # Android. Version pinned by rea, see pkgs/jadx-headless-mcp.
            REA_JADX_MCP_JAR = "${pkgs.jadx-headless-mcp}/share/java/jadx-headless-mcp.jar";
            REA_APKTOOL_COMMAND = lib.getExe pkgs.unstable.apktool;
            REA_ADB_PATH = "${pkgs.unstable.android-tools}/bin/adb";
            REA_FIRMWARE_PRLIMIT_COMMAND = prlimit;
            REA_JAVASCRIPT_PRLIMIT_COMMAND = prlimit;
            REA_TSHARK_PRLIMIT_COMMAND = prlimit;
            REA_EVM_PRLIMIT_COMMAND = prlimit;
          };
      };
    };
  };
}

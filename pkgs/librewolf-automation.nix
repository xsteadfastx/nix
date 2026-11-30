{
  stdenv,
  librewolf-unwrapped,
  perl,
  unzip,
  zip,
}:

# LibreWolf for the MCP automation browser, with one patch: never publish the
# "browser is under automation" flag to content processes.
#
# Why: geckodriver/MCP drive LibreWolf over WebDriver BiDi and Marionette, and
# both servers set `navigator.webdriver = true` on every page. Cloudflare's
# Turnstile reads that flag and loops the challenge forever -- the checkbox
# reloads the challenge instead of solving it, so a Cloudflare-protected site is
# unreachable from the MCP browser (measured 2026-11-30).
#
# The pref trick people suggest (`dom.webdriver.enabled = false`) does nothing in
# Firefox; verified here. What does work is this source patch: both modules
# publish the flag through RemoteAgent/Marionette `updateWebdriverActiveFlag()`,
# so the property can only be silenced where it is written. Patch taken from the
# approach of github.com/iacore/librewolf-omp-remote-control (docs/stealth.md),
# reduced to the one line that matters.
#
# Both remote servers still start, still accept clients, and the browser stays
# fully drivable -- only the value published to web content changes. Nothing else
# about the browser is touched, so this cannot weaken the daily driver: the
# package is used solely via --firefoxPath in the coding-agent MCP config, while
# home-manager/modules/librewolf.nix keeps shipping the stock build.
stdenv.mkDerivation {
  pname = "librewolf-automation";
  inherit (librewolf-unwrapped) version;

  dontUnpack = true;
  nativeBuildInputs = [
    perl
    unzip
    zip
  ];

  buildPhase = ''
    runHook preBuild

    mkdir -p $out
    # Plain copy, not a hardlink farm: the build sandbox refuses to link across
    # the bind-mounted source store path ("Invalid cross-device link"). 188 MB,
    # and only one file differs.
    cp -a ${librewolf-unwrapped}/. $out/
    # The store copy is read-only; unlink needs write on the directory.
    chmod -R u+w $out

    omni=$out/lib/librewolf/omni.ja
    work=$(mktemp -d)
    # omni.ja carries a 4-byte prefix before the archive, so unzip warns and
    # exits non-zero ("compensating") even though it extracts everything. Judge
    # it by the files, not by the exit code.
    unzip -q -d "$work" "$omni" || true
    test -f "$work/chrome/remote/content/components/RemoteAgent.sys.mjs" || {
      echo "librewolf-automation: omni.ja did not unpack" >&2
      exit 1
    }

    for module in RemoteAgent Marionette; do
      file="$work/chrome/remote/content/components/$module.sys.mjs"
      # Guard, not a guess: if upstream renames the key or the expression, the
      # build fails here instead of silently producing a browser that still
      # leaks navigator.webdriver.
      grep -q 'SHARED_DATA_IS_BROWSER_AUTOMATION_KEY,' "$file" || {
        echo "librewolf-automation: $module.sys.mjs lost SHARED_DATA_IS_BROWSER_AUTOMATION_KEY" >&2
        exit 1
      }
      grep -q 'value && this\.#isBrowserAutomation' "$file" || {
        echo "librewolf-automation: $module.sys.mjs lost the automation expression" >&2
        exit 1
      }
      perl -0pi -e 's/(SHARED_DATA_IS_BROWSER_AUTOMATION_KEY,\s*)value && this\.#isBrowserAutomation/''${1}false/' "$file"
      # The match spans a newline, so grep cannot see it: check the whole file.
      perl -0ne 'exit(/SHARED_DATA_IS_BROWSER_AUTOMATION_KEY,\s*false/ ? 0 : 1)' "$file" || {
        echo "librewolf-automation: patch did not apply to $module.sys.mjs" >&2
        exit 1
      }
    done

    # Mozilla's archive cannot be updated in place (its central directory sits
    # first, after a 4-byte prefix, so zip offsets do not match a normal ZIP).
    # Rebuild a plain stored-entry archive from the unpacked tree instead.
    rm -f "$omni"
    ( cd "$work" && zip -q -0 -X -r "$omni" . )

    runHook postBuild
  '';

  # The tree is a hardlink farm of librewolf-unwrapped plus one replaced file.
  dontPatchELF = true;
  dontStrip = true;
  dontPatchShebangs = true;

  # Deliberately no passthru.updateScript: the version IS librewolf-unwrapped's,
  # and update-packages.nix would otherwise try to nix-update this patch.
  passthru = {
    inherit (librewolf-unwrapped) version;
  };

  meta = librewolf-unwrapped.meta // {
    description = "LibreWolf that never publishes navigator.webdriver to web content (MCP automation browser)";
    mainProgram = "librewolf";
  };
}

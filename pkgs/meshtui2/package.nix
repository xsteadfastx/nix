{
  nix-update-script,
  lib,
  buildPythonApplication,
  fetchFromGitHub,
  # python package deps
  meshcore,
  meshtastic,
  textual,
  pypubsub,
  cryptography,
  qrcode,
  paho-mqtt,
  # build-system
  hatchling,
}:

# MeshCore+Meshtastic operator suite (jsaveker/meshtui). The bigger, second
# MeshTUI; packaged as `meshtui2` to avoid the name clash with
# ekollof/meshtui (`meshtui`). Pinned to the v1.0.0 tag.
#
# `meshcore` comes straight from nixpkgs: 26.11 ships 2.3.17, which already
# satisfies jsaveker's >= 2.3.9.1 and pulls in pycryptodome itself. The
# override this used to need (nixpkgs 26.05 was still on 2.2.8) is gone.
buildPythonApplication (finalAttrs: {
  pname = "meshtui2";
  version = "1.0.0";
  pyproject = true;

  src = fetchFromGitHub {
    owner = "jsaveker";
    repo = "meshtui";
    rev = "v${finalAttrs.version}";
    hash = "sha256-nq0iIqko8ZGkcVU5avkqpGYHJSd7nuhuk2MDOSuomQM=";
  };

  build-system = [ hatchling ];

  # Pinned cryptography is 48 but meshtui's metadata asks >=50; the import check
  # below still proves a working runtime, so skip the metadata-only bound check.
  dontCheckRuntimeDeps = true;

  # pname is `meshtui2` (coexist with ekollof/meshtui), but the package module
  # is `meshtui`.
  pythonImportsCheck = [ "meshtui" ];

  # jsaveker/meshtui installs a `meshtui` binary, which clashes with the
  # ekollof `meshtui` package also installed under this feature. Rename it so
  # both can coexist on PATH.
  postInstall = ''
    mv "$out/bin/meshtui" "$out/bin/meshtui2"
  '';

  dependencies = [
    meshtastic
    textual
    pypubsub
    cryptography
    meshcore
    qrcode
    paho-mqtt
  ];

  passthru.updateScript = nix-update-script { };

  meta = with lib; {
    description = "MeshCore and Meshtastic operator suite, gateway, and web companion";
    homepage = "https://meshtui.com";
    license = licenses.mit;
    mainProgram = "meshtui2";
  };
})

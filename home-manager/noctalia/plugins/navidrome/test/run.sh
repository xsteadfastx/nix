#!/bin/sh
# Run the plugin's assertions against test/mock.luau:
#   nix shell nixpkgs#luau -c test/run.sh
#
# Luau gives every module its own globals, so a module cannot see a `noctalia`
# mock the test set up (and top-level globals are read-only in the CLI). The
# runner therefore works on temporary copies: a host mock injected into
# api.luau, and each entry script concatenated with a head that declares the
# globals the host provides and a tail that holds the assertions.
set -eu

here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/lib"
cp "$here/mock.luau" "$tmp/lib/mock.luau"
cp "$root/lib/api.luau" "$tmp/lib/api.luau"
sed -i '1i local noctalia = require("./mock").noctalia' "$tmp/lib/api.luau"

cp "$here/api_test.luau" "$tmp/api_test.luau"
(cd "$tmp" && luau api_test.luau)

for entry in panel launcher service; do
	sed 's|require("./lib/api.luau")|require("./lib/api")|' "$root/$entry.luau" >"$tmp/$entry.body.luau"
	cat "$here/$entry.head.luau" "$tmp/$entry.body.luau" "$here/$entry.tail.luau" >"$tmp/${entry}_test.luau"
	(cd "$tmp" && luau "${entry}_test.luau")
done

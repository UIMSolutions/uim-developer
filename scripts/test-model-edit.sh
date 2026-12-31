#!/usr/bin/env bash
set -euo pipefail
cli="$(realpath "${1:?CLI path required}")"
work="$(mktemp -d)"
trap 'rm -rf "$work"' EXIT
cd "$work"
preview=(model preview Asset --project sample --field site:string --field number:long --keys site,number --format json)
"$cli" "${preview[@]}" > original.json
cp original.json before.json
"$cli" model edit --model original.json --add active:bool > added.json
"$cli" "${preview[@]}" --field active:bool > expected.json
cmp added.json expected.json
"$cli" model edit --model added.json --remove active > restored.json
cmp original.json restored.json
ln -s original.json linked.json
reject() {
    local rc=0
    "$cli" model edit "$@" >out 2>err || rc=$?
    test "$rc" = 2 && test ! -s out && test -s err || exit 1
}
reject --model original.json --remove site
reject --model original.json --remove number
reject --model original.json --remove missing
reject --model original.json --add site:int
reject --model original.json --add flag:Missing
reject --model original.json --add flag:bool --remove site
reject --model linked.json --add active:bool
reject --model original.json --add ''
cmp original.json before.json
echo "Model edit round trip and rejection checks passed"

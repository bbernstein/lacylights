#!/usr/bin/env bash
# Tests scripts/update-claude-token.sh against fake `gh` and `claude` commands;
# makes no network calls.
set -euo pipefail
cd "$(dirname "$0")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/gh" <<'FAKE'
#!/usr/bin/env bash
args="$*"
[[ "$args" == *sk-ant* ]] && { echo "token passed as an argument" >&2; exit 9; }
case "$args" in
  "api graphql --paginate "*"isArchived: false"*"owner=o"*)
    [ -n "${FAIL_FIND:-}" ] && { echo "HTTP 502" >&2; exit 1; }
    # Two pages, as `gh --paginate` handles them.
    printf '%s\n' '[{"name":"lacylights-two","object":{"id":"x"}},{"name":"lacylights-none","object":null}]' \
      '[{"name":"lacylights-one","object":{"id":"x"}},{"name":"other","object":{"id":"x"}}]' |
      jq '{data: {repositoryOwner: {repositories: {nodes: .}}}}' | jq -r "${args##*--jq }" ;;
  "secret list -R o/lacylights-one --app actions "*)
    printf '[{"name":"OTHER","updatedAt":"2026-01-01T00:00:00Z"},{"name":"CLAUDE_CODE_OAUTH_TOKEN","updatedAt":"2020-01-02T03:04:05Z"}]' | jq -r "${args##*--jq }" ;;
  "secret list -R o/lacylights-two --app actions "*)
    printf '[{"name":"CLAUDE_CODE_OAUTH_TOKEN","updatedAt":"2099-01-02T03:04:05Z"}]' | jq -r "${args##*--jq }" ;;
  "secret list "*) [ -z "${FAIL_LIST:-}" ] ;;
  "secret set CLAUDE_CODE_OAUTH_TOKEN -R o/"*)
    where="${5#o/lacylights-}/$7"
    value="$(cat)"
    [ "$where" = "${FAIL_SET:-}" ] && exit 1
    echo "$where=$value" >> "$SET" ;;
  *) echo "unexpected gh call: $args" >&2; exit 9 ;;
esac
FAKE
cat > "$tmp/claude" <<'FAKE'
#!/usr/bin/env bash
[[ "$*" == *sk-ant* ]] && exit 9
[ -n "${ANTHROPIC_API_KEY:-}" ] && { echo OK; exit; } # would hide a bad token
[ "$CLAUDE_CODE_OAUTH_TOKEN" = sk-ant-oat01-good ] && { echo OK; exit; }
echo "401 for $CLAUDE_CODE_OAUTH_TOKEN"; exit 1
FAKE
chmod +x "$tmp/gh" "$tmp/claude"
export PATH="$tmp:$PATH" SET="$tmp/set" REPO_OWNER=o

fails=0
# check <name> <input> <expected exit> <expected copies set> <expected output> [VAR=value...] [-- args]
check() {
  local name="$1" input="$2" want_rc="$3" want="$4" want_out="$5" rc=0 got
  shift 5
  local vars=()
  while [ $# -gt 0 ] && [ "$1" != "--" ]; do vars+=("$1"); shift; done
  [ $# -gt 0 ] && shift
  : > "$SET"
  printf '%b' "$input" | env ${vars[@]+"${vars[@]}"} scripts/update-claude-token.sh "$@" > "$tmp/out" 2>&1 || rc=$?
  got="$(sort "$SET" | tr '\n' ' ')"
  if [ "$rc" = "$want_rc" ] && [ "$got" = "$want" ] && grep -qE -- "$want_out" "$tmp/out" &&
     ! grep -q 'sk-ant-oat01' "$tmp/out"; then
    echo "PASS: $name"
  else
    echo "FAIL: $name (exit $rc, want $want_rc; set '$got', want '$want'; want output '$want_out')"
    cat "$tmp/out"
    fails=$((fails + 1))
  fi
}

t=sk-ant-oat01-good
every="one/actions=$t one/dependabot=$t two/actions=$t two/dependabot=$t "
check "sets both copies in every repo with the review workflow" "$t\n" 0 "$every" '^Done'
check "joins a token pasted with line breaks and spaces" "sk-ant-oat01\n  -good \n" 0 "$every" '^Done'
check "a rejected token changes nothing and isn't printed" "sk-ant-oat01-bad\n" 1 "" '401 for \[token\]'
check "an API key in the environment can't hide a bad token" "sk-ant-oat01-bad\n" 1 "" 'rejected' ANTHROPIC_API_KEY=x
check "something else pasted changes nothing" "hello\n" 1 "" 'Nothing was changed'
check "empty input changes nothing" "" 1 "" 'Nothing was changed'
check "a failed copy is reported and the rest continue" "$t\n" 1 \
  "one/actions=$t two/actions=$t two/dependabot=$t " 'one: dependabot FAILED' FAIL_SET=one/dependabot
check "a failed repo search stops before any change" "$t\n" 1 "" 'HTTP 502' FAIL_FIND=1
check "--check shows an expired copy" "" 0 "" 'one +actions +2020-01-02  2021-01-01  EXPIRED$' -- --check
check "--check shows a current copy" "" 0 "" 'two +actions +2099-01-02  2100-01-02$' -- --check
check "--check shows a missing copy" "" 0 "" 'one +dependabot +missing$' -- --check
check "--check fails when a copy can't be read" "" 1 "" 'one +dependabot +could not be read$' FAIL_LIST=1 -- --check
check "unknown argument is rejected" "" 2 "" 'Usage' -- --nope
[ "$fails" = 0 ]

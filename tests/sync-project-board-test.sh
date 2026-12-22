#!/usr/bin/env bash
# Tests scripts/sync-project-board.sh against a fake `gh`; makes no network calls.
set -euo pipefail
cd "$(dirname "$0")/.."

tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

cat > "$tmp/gh" <<'FAKE'
#!/usr/bin/env bash
args="$*"
page() { printf '{"data":{"repository":{"items":{"nodes":[%s]}}}}\n' "$1"; }
item() { printf '{"id":"%s","title":"SECRET","author":%s,"projectItems":{"nodes":[%s]}}' "$1" "$2" "$3"; }
on() { printf '{"project":{"id":"%s"}}' "$1"; }
me='{"login":"someone"}'; bot='{"login":"dependabot"}'
case "$args" in
  *addProjectV2ItemById*)
    id="${args##*content=}"
    [ "$id" = "${FAIL_ADD:-}" ] && exit 1
    echo "$id" >> "$ADDED" ;;
  *projectV2\(number*)
    [ -n "${NO_REPOS:-}" ] && { echo '{"data":{"user":{"projectV2":{"id":"P","repositories":{"nodes":[]}}}}}'; exit; }
    echo '{"data":{"user":{"projectV2":{"id":"P","repositories":{"nodes":[
      {"nameWithOwner":"o/one","isArchived":false},
      {"nameWithOwner":"o/old","isArchived":true},
      {"nameWithOwner":"o/two","isArchived":false}]}}}}}' ;;
  *pullRequests\(*name=one*) page "$(item pr-bot "$bot" ''),$(item pr-human "$me" ''),$(item pr-ghost null '')" ;;
  *issues\(*name=one*)
    [ -n "${FAIL_LIST:-}" ] && exit 1
    # Two pages, as `gh --paginate` prints them.
    page "$(item i-new "$me" ''),$(item i-on "$me" "$(on P)")"
    page "$(item i-other "$me" "$(on OTHER)"),$(item i-ghost null '')" ;;
  *issues\(*name=two*) page "$(item i-two "$me" '')" ;;
  *pullRequests\(*name=two*) page "" ;;
  *) echo "unexpected gh call: $args" >&2; exit 9 ;;
esac
FAKE
chmod +x "$tmp/gh"
export PATH="$tmp:$PATH" ADDED="$tmp/added"

fails=0
# check <name> <expected exit> <expected IDs added, sorted> [VAR=value...] [-- script args]
check() {
  local name="$1" want_rc="$2" want="$3" rc=0 got
  shift 3
  local vars=()
  while [ $# -gt 0 ] && [ "$1" != "--" ]; do vars+=("$1"); shift; done
  [ $# -gt 0 ] && shift
  : > "$ADDED"
  env ${vars[@]+"${vars[@]}"} scripts/sync-project-board.sh "$@" > "$tmp/out" 2>&1 || rc=$?
  got="$(sort "$ADDED" | tr '\n' ' ')"
  if [ "$rc" = "$want_rc" ] && [ "$got" = "$want" ] && ! grep -q SECRET "$tmp/out"; then
    echo "PASS: $name"
  else
    echo "FAIL: $name (exit $rc, want $want_rc; added '$got', want '$want')"
    cat "$tmp/out"
    fails=$((fails + 1))
  fi
}

check "adds missing issues and Dependabot PRs only" 0 "i-ghost i-new i-other i-two pr-bot "
check "dry run adds nothing" 0 "" -- --dry-run
check "a failed add is reported and the rest continue" 1 "i-ghost i-other i-two pr-bot " FAIL_ADD=i-new
check "a repo that can't be listed doesn't stop the others" 1 "i-two " FAIL_LIST=1
check "no linked repos is an error" 1 "" NO_REPOS=1
check "unknown argument is rejected" 2 "" -- --nope
[ "$fails" = 0 ]

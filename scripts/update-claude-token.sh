#!/usr/bin/env bash
# Set CLAUDE_CODE_OAUTH_TOKEN, the token the Claude PR reviewers use, in every
# LacyLights repo at once. You paste it one time.
#
# When: once a year (the token lasts 1 year), or when the Claude reviewers fail
#       within seconds on every PR.
#
# How:  1. claude setup-token               sign in; it prints a new token
#       2. scripts/update-claude-token.sh   paste the token when asked
#
#       scripts/update-claude-token.sh --check   show the age of each copy and
#                                                change nothing
#
# Repos are found, not listed here: every unarchived lacylights* repo that has
# .github/workflows/claude-code-review.yml. New repos are picked up by themselves.
#
# Each repo gets two copies, because GitHub keeps them apart: the "actions" one
# is used for PRs from people, the "dependabot" one for PRs from Dependabot.
#
# The token is tested with one small Claude request before anything is changed.
# It is never printed, saved to disk or passed as a command-line argument.
#
# Needs: gh (signed in, with admin access to the repos) and claude.
# Env:   REPO_OWNER (default bbernstein)
set -euo pipefail

owner="${REPO_OWNER:-bbernstein}"
secret=CLAUDE_CODE_OAUTH_TOKEN
marker=.github/workflows/claude-code-review.yml
check=false
case "${1:-}" in
  "") ;;
  --check) check=true ;;
  *) echo "Usage: $0 [--check]" >&2; exit 2 ;;
esac

# shellcheck disable=SC2016 # $variables below belong to GraphQL, not the shell
query='query($owner: String!, $file: String!, $endCursor: String) {
  repositoryOwner(login: $owner) {
    repositories(first: 100, after: $endCursor, isArchived: false, ownerAffiliations: OWNER) {
      pageInfo { hasNextPage endCursor }
      nodes { name object(expression: $file) { id } }
    }
  }
}'
found="$(gh api graphql --paginate -f query="$query" -f owner="$owner" -f file="HEAD:$marker" \
  --jq '.data.repositoryOwner.repositories.nodes[]
        | select((.name | startswith("lacylights")) and .object) | .name')"
repos=()
while IFS= read -r repo; do [ -n "$repo" ] && repos+=("$repo"); done < <(sort <<<"$found")
if [ "${#repos[@]}" = 0 ]; then
  echo "No lacylights* repo of $owner has $marker" >&2
  exit 1
fi

# show_copy <repo> <actions|dependabot>: print one line of the --check table.
show_copy() {
  local dates
  dates="$(gh secret list -R "$owner/$1" --app "$2" --json name,updatedAt \
    --jq ".[] | select(.name == \"$secret\") | .updatedAt | fromdate
          | (. + 365 * 86400) as \$end | [., \$end | strftime(\"%Y-%m-%d\")] | join(\"  \")
            + (if now >= \$end then \"  EXPIRED\" else \"\" end)")" || dates="could not be read"
  printf '%-24s %-11s %s\n' "$1" "$2" "${dates:-missing}"
}

if [ "$check" = true ]; then
  table="$(for repo in "${repos[@]}"; do
    for app in actions dependabot; do show_copy "$repo" "$app" & done
  done; wait)"
  printf '%-24s %-11s %-11s %s\n' REPO COPY SET "EXPIRES (if the token was new when set)"
  sort <<<"$table"
  if [[ "$table" == *"could not be read"* ]]; then exit 1; fi
  exit 0
fi

echo "This will set $secret (actions and dependabot copies) in:"
printf '  %s\n' "${repos[@]}"
echo "To get a new token, run 'claude setup-token' in another terminal."
printf 'Paste the token and press Return (it stays hidden): '
# Keep echo off across all the reads below, not just during each one.
if [ -t 0 ]; then stty -echo; trap 'stty echo' EXIT; fi
token=""
IFS= read -rs token || true
# A token copied from a narrow terminal can hold line breaks: collect the rest.
while IFS= read -rs -t 1 more; do token+="$more"; done
token="${token//[[:space:]]/}"
if [ -t 0 ]; then stty echo; trap - EXIT; fi
echo
if [[ "$token" != sk-ant-oat* ]]; then
  echo "That isn't a token from 'claude setup-token' (they start with sk-ant-oat). Nothing was changed." >&2
  exit 1
fi

echo "Testing the token..."
# Without the unset variables and settings, claude could use another credential
# and pass a bad token.
if ! result="$(cd / && env -u ANTHROPIC_API_KEY -u ANTHROPIC_AUTH_TOKEN -u CLAUDECODE \
  -u CLAUDE_CODE_USE_BEDROCK -u CLAUDE_CODE_USE_VERTEX -u CLAUDE_CODE_USE_FOUNDRY \
  CLAUDE_CODE_OAUTH_TOKEN="$token" \
  claude -p "Reply with OK" --model haiku --setting-sources "" --strict-mcp-config \
  --tools "" --no-session-persistence </dev/null 2>&1)"; then
  echo "Claude rejected the token. Nothing was changed. It said:" >&2
  echo "${result//"$token"/[token]}" >&2
  exit 1
fi

failed=0
for repo in "${repos[@]}"; do
  for app in actions dependabot; do
    # printf is built into the shell, so the token isn't visible in `ps`.
    if printf '%s' "$token" | gh secret set "$secret" -R "$owner/$repo" --app "$app" >/dev/null; then
      echo "$repo: $app updated"
    else
      echo "$repo: $app FAILED" >&2
      failed=1
    fi
  done
done
if [ "$failed" = 1 ]; then
  echo "Some copies were not updated. Running this again with the same token is safe." >&2
  exit 1
fi
echo "Done. Re-run any failed Claude review checks on open PRs."

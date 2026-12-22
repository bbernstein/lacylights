#!/usr/bin/env bash
# Add every open issue and open Dependabot PR to the LacyLights project board.
#
# Covers each repo linked to the project, so linking a new repo on GitHub is
# enough to include it. Items already on the board (archived ones too) are left
# alone. The project's built-in workflows set the status: Todo when an item is
# added, Done when it is closed or merged.
#
# Usage: sync-project-board.sh [--dry-run]
# Needs: gh with a token that has the `project` and `repo` scopes, and jq.
# Env:   PROJECT_OWNER (default bbernstein), PROJECT_NUMBER (default 2)
#
# The Actions log of this repo is public and some linked repos are private, so
# print only repo names and counts, never titles.
set -euo pipefail

owner="${PROJECT_OWNER:-bbernstein}"
number="${PROJECT_NUMBER:-2}"
dry_run=false
case "${1:-}" in
  "") ;;
  --dry-run) dry_run=true ;;
  *) echo "Usage: $0 [--dry-run]" >&2; exit 2 ;;
esac

# shellcheck disable=SC2016 # $variables below belong to GraphQL, not the shell
project_query='query($owner: String!, $number: Int!) {
  user(login: $owner) { projectV2(number: $number) {
    id
    repositories(first: 100) { nodes { nameWithOwner isArchived } }
  } }
}'
# shellcheck disable=SC2016
issues_query='query($owner: String!, $name: String!, $endCursor: String) {
  repository(owner: $owner, name: $name) {
    items: issues(first: 100, states: OPEN, after: $endCursor) {
      pageInfo { hasNextPage endCursor }
      nodes { id author { login } projectItems(first: 50) { nodes { project { id } } } }
    }
  }
}'
prs_query="${issues_query/items: issues(/items: pullRequests(}"
# shellcheck disable=SC2016
add_mutation='mutation($project: ID!, $content: ID!) {
  addProjectV2ItemById(input: {projectId: $project, contentId: $content}) { item { id } }
}'

project="$(gh api graphql -f query="$project_query" -f owner="$owner" -F number="$number")"
project_id="$(jq -er '.data.user.projectV2.id' <<<"$project")"
repos="$(jq -r '.data.user.projectV2.repositories.nodes[] | select(.isArchived | not) | .nameWithOwner' <<<"$project")"
if [ -z "$repos" ]; then
  echo "No repos are linked to project $number of $owner" >&2
  exit 1
fi

# list_missing <owner/name> <query> <jq author filter>
# Prints the node ID of each matching open item that isn't on the board yet.
list_missing() {
  local pages
  pages="$(gh api graphql --paginate -f query="$2" -f owner="${1%%/*}" -f name="${1#*/}")" || return 1
  jq -r --arg project "$project_id" ".data.repository.items.nodes[] | select($3)
    | select(any(.projectItems.nodes[]; .project.id == \$project) | not) | .id" <<<"$pages"
}

failed=0
while IFS= read -r repo; do
  if ! issues="$(list_missing "$repo" "$issues_query" 'true')" ||
     ! prs="$(list_missing "$repo" "$prs_query" '.author.login == "dependabot"')"; then
    echo "$repo: could not list open items" >&2
    failed=1
    continue
  fi
  added=0
  for id in $issues $prs; do
    if [ "$dry_run" = false ] &&
       ! gh api graphql -f query="$add_mutation" -f project="$project_id" -f content="$id" >/dev/null; then
      echo "$repo: could not add an item" >&2
      failed=1
      continue
    fi
    added=$((added + 1))
  done
  if [ "$dry_run" = true ]; then
    echo "$repo: $added to add"
  else
    echo "$repo: $added added"
  fi
done <<<"$repos"
exit "$failed"

#!/usr/bin/env bash
# Check the reviewed baseline against GitHub. Only --apply may create a missing rule.
set -euo pipefail

apply=false
if [[ $# == 1 && $1 == --apply ]]; then
  apply=true
elif [[ $# != 0 ]]; then
  echo "Usage: protect-main.sh [--apply]" >&2
  exit 2
fi

repo=Molterra/molterra-data-platform
script_dir=$(cd -- "$(dirname -- "$0")" && pwd)
policy="$script_dir/../.github/rulesets/main.json"
endpoint="repos/$repo/rulesets"
policy_name=$(jq -er '.name' "$policy")

# Preserve the GitHub error (e.g. a plan restriction) before trying to parse a result.
pages=$(gh api --hostname github.com --paginate --slurp "$endpoint?includes_parents=false&per_page=100")
ids=$(jq -ce --arg name "$policy_name" '
  if type == "array" and length > 0 and all(.[]; type == "array") then
    [.[][] | select(.name == $name) | .id]
  else error("Unexpected ruleset listing") end
' <<< "$pages")
case "$(jq length <<< "$ids")" in
  0)
    if [[ $apply == false ]]; then
      echo "Missing ruleset on $repo: $policy_name. Use --apply to create it." >&2
      exit 1
    fi
    rule_id=$(gh api --hostname github.com --method POST "$endpoint" --input "$policy" --jq '.id')
    ;;
  1) rule_id=$(jq -er '.[0]' <<< "$ids") ;;
  *) echo "Multiple repository rulesets named $policy_name. Inspect their IDs." >&2; exit 1 ;;
esac

echo "Verifying ruleset $rule_id on $repo"
live_rule=$(gh api --hostname github.com "$endpoint/$rule_id")
if ! jq -e --slurpfile desired "$policy" '
  . as $live | $desired[0] as $want |
  def params($type): first(.rules[] | select(.type == $type) | .parameters);
  ($live | params("pull_request")) as $review |
  ($want | params("pull_request")) as $review_goal |
  ($live | params("required_status_checks")) as $ci |
  $live.name == $want.name and $live.enforcement == "active" and
  $live.target == "branch" and $live.conditions.ref_name == $want.conditions.ref_name and
  $live.bypass_actors == [] and
  all($want.rules[].type; . as $type | any($live.rules[]; .type == $type)) and
  $review.allowed_merge_methods == ["squash"] and
  $review.required_approving_review_count >= $review_goal.required_approving_review_count and
  ($review_goal.require_code_owner_review == false or $review.require_code_owner_review == true) and
  $review.dismiss_stale_reviews_on_push == true and $review.require_last_push_approval == true and
  $review.required_review_thread_resolution == true and $ci.strict_required_status_checks_policy == true and
  all(($want | params("required_status_checks")).required_status_checks[];
    . as $check | any($ci.required_status_checks[]; .context == $check.context and .integration_id == $check.integration_id))
' <<< "$live_rule" >/dev/null; then
  echo "Ruleset $rule_id differs from the reviewed protection requirements." >&2
  exit 1
fi

active=$(gh api --hostname github.com --paginate --slurp "repos/$repo/rules/branches/main?per_page=100")
if ! jq -e --argjson id "$rule_id" --slurpfile desired "$policy" '
  [.[][] | select(.ruleset_id == $id) | .type] as $effective |
  all($desired[0].rules[].type; . as $type | $effective | index($type) != null)
' <<< "$active" >/dev/null; then
  echo "GitHub does not report every rule in $rule_id as active on main." >&2
  exit 1
fi

echo "Verified the baseline in ruleset $rule_id on refs/heads/main."

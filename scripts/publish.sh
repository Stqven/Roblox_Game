#!/usr/bin/env bash
# Publishes a built .rbxl to Roblox and waits for the result.
# Usage: ROBLOX_API_KEY=... PLACE_ID=... scripts/publish.sh game.rbxl
set -euo pipefail

file="${1:?Usage: publish.sh <file.rbxl>}"
: "${PLACE_ID:?PLACE_ID is not set}"
: "${ROBLOX_API_KEY:?ROBLOX_API_KEY is not set. Add it as a GitHub Actions secret}"

api="https://apis.roblox.com/assets/v1"

response=$(curl --silent --show-error --fail-with-body --request PATCH "$api/assets/$PLACE_ID" \
  --header "x-api-key: $ROBLOX_API_KEY" \
  --form-string "request={\"assetId\": $PLACE_ID, \"assetType\": \"Place\", \"published\": true}" \
  --form "fileContent=@$file;type=application/octet-stream") || {
  echo "Upload failed: $response" >&2
  exit 1
}

operation=$(jq -r '.path // empty' <<<"$response")
if [[ -z "$operation" ]]; then
  echo "Unexpected response: $response" >&2
  exit 1
fi

for _ in {1..60}; do
  # A failed status check is retried rather than treated as a failed publish.
  status=$(curl --silent --show-error --fail "$api/$operation" \
    --header "x-api-key: $ROBLOX_API_KEY") || status='{}'

  if [[ $(jq -r '.done // false' <<<"$status") == "true" ]]; then
    if [[ $(jq -r '.response.isPublished // false' <<<"$status") == "true" ]]; then
      echo "Published version $(jq -r '.response.revisionId' <<<"$status")"
      exit 0
    fi
    echo "Publish failed: $status" >&2
    exit 1
  fi
  sleep "${POLL_SECONDS:-5}"
done

echo "Timed out waiting for Roblox to finish publishing" >&2
exit 1

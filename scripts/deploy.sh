#!/usr/bin/env bash
# Run from the VM's repository root with the full commit SHA to deploy.
set -euo pipefail

deploy_sha="${1:?Usage: bash scripts/deploy.sh <commit-sha>}"
[[ "$deploy_sha" =~ ^[0-9a-f]{40}$ ]] || { echo "Expected a full commit SHA" >&2; exit 1; }

repo_dir="$(pwd)"
deploy_root="${DEPLOY_ROOT:-$HOME/.local/share/attachement}"
mkdir -p "$deploy_root/releases"
exec 9>"$deploy_root/deploy.lock"
flock -w 120 9

if [[ ! -f "$repo_dir/.env.local" ]]; then
  echo "Create $repo_dir/.env.local with the production settings first" >&2
  exit 1
fi

release_dir="$(mktemp -d "$deploy_root/releases/$deploy_sha.XXXXXX")"
git archive "$deploy_sha" | tar -x -C "$release_dir"
install -m 600 "$repo_dir/.env.local" "$release_dir/.env.local"
printf '%s\n' "$deploy_sha" > "$release_dir/REVISION"
previous_release="$(readlink "$deploy_root/current" || true)"

compose() {
  local directory="$1"
  local revision="$2"
  shift 2
  # Unique image tags also preserve the active image when retrying a commit.
  DEPLOY_TAG="$(basename "$directory")" DEPLOY_SHA="$revision" \
    docker compose --project-name attachement --project-directory "$directory" \
    -f "$directory/docker-compose.yml" "$@"
}

# Build before replacing the serving container. A failed build exits here.
compose "$release_dir" "$deploy_sha" build app

if compose "$release_dir" "$deploy_sha" up -d --no-build --pull never \
  --wait --wait-timeout 120 app && ln -sfn "$release_dir" "$deploy_root/current"; then
  echo "Deployed $deploy_sha on 127.0.0.1:5179"
  exit 0
fi

echo "Deployment failed. Restoring the previous release." >&2
compose "$release_dir" "$deploy_sha" logs --tail 50 app || true
if [[ -n "$previous_release" ]]; then
  previous_sha="$(cat "$previous_release/REVISION")"
  compose "$previous_release" "$previous_sha" up -d --no-build --pull never \
    --wait --wait-timeout 120 app
else
  compose "$release_dir" "$deploy_sha" down
fi
exit 1

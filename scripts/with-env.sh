#!/usr/bin/env bash
# Load repo-root .env into the environment, then exec the given command.
# Usage: ./scripts/with-env.sh ansible-playbook playbooks/tier0.yml --check
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
if [[ -f .env ]]; then
  set -a
  # shellcheck disable=SC1091
  source "$ROOT/.env"
  set +a
fi
exec "$@"

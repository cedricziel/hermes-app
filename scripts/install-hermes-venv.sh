#!/usr/bin/env bash
# Installs the hermes-agent checkout in $1 into the virtualenv $2, from the
# uv.lock that checkout ships. Any remaining arguments go to `uv sync` (for
# example `--extra mcp`).
#
#   scripts/install-hermes-venv.sh <checkout> <venv> [uv sync args...]
#
# Hermes settles its own dependency conflicts with [tool.uv]
# override-dependencies, which `uv pip install` ignores: resolving its
# pyproject.toml from scratch fails as soon as a transitive pin conflicts.
# Install exactly the set upstream locked instead, and fail loudly rather than
# falling back to a resolution that would break on the next pin.
#
# Requires: uv.
set -euo pipefail

PROJECT="$1"
VENV="$2"
shift 2

if [[ ! -f "$PROJECT/uv.lock" ]]; then
  echo "refusing: $PROJECT ships no uv.lock, and the dependency conflicts Hermes resolves in [tool.uv] cannot be resolved without one" >&2
  exit 4
fi

# uv reads UV_PROJECT_ENVIRONMENT relative to the project, not the caller, so
# a relative venv would land inside the checkout. Resolve both.
PROJECT="$(cd "$PROJECT" && pwd -P)"
mkdir -p "$(dirname "$VENV")"
VENV="$(cd "$(dirname "$VENV")" && pwd -P)/$(basename "$VENV")"

UV_NO_CONFIG=1 UV_PROJECT_ENVIRONMENT="$VENV" \
  uv sync --quiet --frozen --no-dev --python 3.14 --project "$PROJECT" "$@"

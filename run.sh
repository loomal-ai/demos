#!/usr/bin/env bash
# One-shot launcher for any Loomal use case.
#
#   ./run.sh                  → list available use cases
#   ./run.sh shopper          → run the autonomous shopper
#   ./run.sh heroku-login     → run the autonomous Heroku login
#
# On first run it creates a shared venv at demo/.venv, installs deps, and
# downloads Chromium for Playwright. Subsequent runs reuse the venv.
set -euo pipefail

cd "$(dirname "$0")"

USECASES=$(find . -maxdepth 2 -name run.py -not -path './.venv/*' | sed 's|^\./||;s|/run.py$||' | sort)

if [ $# -eq 0 ]; then
  echo "Usage: $0 <use-case>"
  echo
  echo "Available use cases:"
  for uc in $USECASES; do echo "  • $uc"; done
  exit 1
fi

USECASE="$1"
if [ ! -f "$USECASE/run.py" ]; then
  echo "!! Use case '$USECASE' not found. Available:"
  for uc in $USECASES; do echo "  • $uc"; done
  exit 1
fi

if [ ! -f "$USECASE/.env" ]; then
  echo "!! $USECASE/.env is missing. Copy from $USECASE/.env.example and fill it in."
  exit 1
fi

# ---- one-time setup --------------------------------------------------------

if ! command -v uv >/dev/null 2>&1; then
  echo "==> Installing uv (fast Python package manager)..."
  curl -LsSf https://astral.sh/uv/install.sh | sh
  export PATH="$HOME/.local/bin:$PATH"
fi

if [ ! -d .venv ]; then
  echo "==> Creating shared venv (.venv) with Python 3.11..."
  uv venv .venv --python=3.11
fi

# shellcheck disable=SC1091
source .venv/bin/activate

# Install / refresh deps (uv is idempotent + fast)
echo "==> Ensuring Python deps are installed..."
uv pip install -q -r requirements.txt

# Make sure Chromium is available for Playwright
if ! python -c "from playwright.sync_api import sync_playwright; sync_playwright().__enter__()" >/dev/null 2>&1; then
  echo "==> Installing Chromium for Playwright (one-time)..."
  npx -y playwright install chromium
fi

# ---- run -------------------------------------------------------------------

echo "==> Launching: $USECASE"
echo
cd "$USECASE"
exec python run.py

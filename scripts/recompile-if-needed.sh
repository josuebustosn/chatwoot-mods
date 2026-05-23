#!/usr/bin/env bash
# =============================================================================
# recompile-if-needed.sh
#
# Corre assets:precompile solamente si al menos un mod instaló un overlay
# frontend o mergeó adiciones de locales. Si no, lo skipea (ahorra ~2 minutos
# por build).
# =============================================================================
set -euo pipefail

STATE_FILE="/tmp/chatwoot-mods-state/needs_recompile"

if [[ ! -f "$STATE_FILE" ]] || [[ "$(cat "$STATE_FILE")" != "true" ]]; then
  echo "==> No hay overlays frontend ni adiciones de locales; skip de recompile de assets."
  exit 0
fi

echo "==> Recompilando assets Vue (esto toma ~2 minutos)..."
cd /app
NODE_OPTIONS='--max-old-space-size=4096' \
  RAILS_ENV=production \
  SECRET_KEY_BASE=dummy_for_precompile \
  bundle exec rake assets:precompile

echo "==> Assets recompilados."

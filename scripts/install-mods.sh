#!/usr/bin/env bash
# =============================================================================
# install-mods.sh
#
# Se ejecuta DENTRO del contexto de build Docker. Lee la env var
# $CHATWOOT_MODS_ENABLED (lista de mods separada por comas) y aplica cada uno
# a la instalación de Chatwoot que vive en /app.
#
# Por cada mod activado, en orden:
#   1. Corre Dockerfile.snippet si existe (apk/apt installs)
#   2. Copia initializer.rb → /app/config/initializers/chatwoot_mods/<mod>.rb
#   3. Copia lib/ → /app/app/   (clases autoload-ables tipo Sidekiq jobs)
#   4. Copia overlay/ → /app/   (overlays frontend Vue/JS — marca flag de recompile)
#   5. Mergea locales.json en los archivos JSON de locales de upstream
#
# Escribe /tmp/chatwoot-mods-state/needs_recompile = "true"|"false" para que
# recompile-if-needed.sh sepa si correr assets:precompile o no.
# =============================================================================
set -euo pipefail

MODS_SRC="/opt/chatwoot-mods/mods"
CHATWOOT_APP="/app"
INIT_DIR="$CHATWOOT_APP/config/initializers/chatwoot_mods"
STATE_DIR="/tmp/chatwoot-mods-state"

mkdir -p "$INIT_DIR" "$STATE_DIR"
echo "false" > "$STATE_DIR/needs_recompile"

if [[ -z "${CHATWOOT_MODS_ENABLED:-}" ]]; then
  echo "WARN: CHATWOOT_MODS_ENABLED está vacío — no se instalarán mods."
  exit 0
fi

echo "============================================"
echo " Instalador de chatwoot-mods"
echo "============================================"
echo " Mods a instalar: $CHATWOOT_MODS_ENABLED"
echo "============================================"

IFS=',' read -ra MODS_ARR <<< "$CHATWOOT_MODS_ENABLED"
for raw_mod in "${MODS_ARR[@]}"; do
  mod="$(echo "$raw_mod" | xargs)"  # trim de espacios
  mod_dir="$MODS_SRC/$mod"
  mod_slug="${mod//-/_}"

  if [[ ! -d "$mod_dir" ]]; then
    echo "ERROR: fuente del mod '$mod' no encontrada en $mod_dir"
    exit 1
  fi

  echo ""
  echo "==> Instalando mod: $mod"

  # 1. Dockerfile snippet (deps del sistema)
  if [[ -f "$mod_dir/Dockerfile.snippet" ]]; then
    echo "    [1] Corriendo Dockerfile snippet (deps del sistema)..."
    bash "$mod_dir/Dockerfile.snippet"
  fi

  # 2. Initializer Rails (monkey patches)
  if [[ -f "$mod_dir/initializer.rb" ]]; then
    echo "    [2] Instalando initializer → config/initializers/chatwoot_mods/${mod_slug}.rb"
    cp "$mod_dir/initializer.rb" "$INIT_DIR/${mod_slug}.rb"
  fi

  # 3. Clases Ruby autoload-ables (jobs, services, etc.)
  if [[ -d "$mod_dir/lib" ]]; then
    echo "    [3] Instalando clases autoload → app/"
    cp -rT "$mod_dir/lib" "$CHATWOOT_APP/app"
  fi

  # 4. Overlays frontend
  if [[ -d "$mod_dir/overlay" ]]; then
    echo "    [4] Aplicando overlay frontend → app/"
    cp -rT "$mod_dir/overlay" "$CHATWOOT_APP"
    echo "true" > "$STATE_DIR/needs_recompile"
  fi

  # 5. Adiciones de locales (deep merge JSON aditivo)
  if [[ -f "$mod_dir/locales.json" ]]; then
    echo "    [5] Mergeando adiciones de locales"
    ruby /opt/chatwoot-mods/scripts/merge-locales.rb \
      "$mod_dir/locales.json" \
      "$CHATWOOT_APP/app/javascript/dashboard/i18n/locale"
    echo "true" > "$STATE_DIR/needs_recompile"
  fi

  echo "    OK"
done

echo ""
echo "============================================"
echo " Todos los mods instalados."
echo " Recompile necesario: $(cat "$STATE_DIR/needs_recompile")"
echo "============================================"

#!/usr/bin/env bash
# =============================================================================
# Helper de build de chatwoot-mods
#
# Envuelve `docker build` con flags amigables y valida los inputs.
#
# Uso:
#   ./build.sh \
#     --chatwoot-version v4.12.0 \
#     --mods audio-ptt-voice,link-previews \
#     --image-name miempresa/chatwoot-modded:custom
#
# Flags opcionales:
#   --base-image chatwoot/chatwoot     (default; cámbialo si usas un fork)
#   --push                              pushea al registry después del build
#   --no-cache                          fuerza build limpio
#
# Ejemplo — solo el fix de audio mínimo:
#   ./build.sh --chatwoot-version v4.12.0 --mods audio-ptt-voice
#
# Ejemplo — los 5 mods (config Trawi en producción):
#   ./build.sh --chatwoot-version v4.12.0 \
#     --mods read-receipts,typing-indicator,audio-ptt-voice,link-previews,campaign-attribution \
#     --image-name trawi/chatwoot-modded:v4.12.0-trawi
# =============================================================================
set -euo pipefail

# Defaults
CHATWOOT_VERSION=""
ENABLED_MODS=""
IMAGE_NAME=""
BASE_IMAGE="chatwoot/chatwoot"
PUSH=false
NO_CACHE=false

# Parseo de flags
while [[ $# -gt 0 ]]; do
  case "$1" in
    --chatwoot-version) CHATWOOT_VERSION="$2"; shift 2 ;;
    --mods)             ENABLED_MODS="$2"; shift 2 ;;
    --image-name)       IMAGE_NAME="$2"; shift 2 ;;
    --base-image)       BASE_IMAGE="$2"; shift 2 ;;
    --push)             PUSH=true; shift ;;
    --no-cache)         NO_CACHE=true; shift ;;
    -h|--help)
      grep '^#' "$0" | sed 's/^# \{0,1\}//'
      exit 0
      ;;
    *)
      echo "ERROR: flag desconocido '$1'" >&2
      echo "Corre '$0 --help' para ver el uso." >&2
      exit 1
      ;;
  esac
done

# Valida flags obligatorios
if [[ -z "$CHATWOOT_VERSION" ]]; then
  echo "ERROR: --chatwoot-version es obligatorio (ej. v4.12.0)" >&2
  exit 1
fi
if [[ -z "$ENABLED_MODS" ]]; then
  echo "ERROR: --mods es obligatorio (separado por comas, ej. audio-ptt-voice,link-previews)" >&2
  exit 1
fi
if [[ -z "$IMAGE_NAME" ]]; then
  IMAGE_NAME="chatwoot-modded:${CHATWOOT_VERSION}-custom"
  echo "INFO: --image-name no se especificó, usando default '$IMAGE_NAME'"
fi

# Valida que cada mod exista
IFS=',' read -ra MODS_ARR <<< "$ENABLED_MODS"
for mod in "${MODS_ARR[@]}"; do
  mod_trimmed="$(echo "$mod" | xargs)"  # trim de espacios
  if [[ ! -d "mods/$mod_trimmed" ]]; then
    echo "ERROR: mod '$mod_trimmed' no encontrado en mods/" >&2
    echo "Mods disponibles:" >&2
    ls -1 mods/ | sed 's/^/  - /' >&2
    exit 1
  fi
done

echo "============================================"
echo " Build de chatwoot-mods"
echo "============================================"
echo " Imagen base:       $BASE_IMAGE:$CHATWOOT_VERSION"
echo " Mods activados:    $ENABLED_MODS"
echo " Imagen resultante: $IMAGE_NAME"
echo " Push post-build:   $PUSH"
echo "============================================"
echo ""

# Build
build_args=(
  --build-arg "CHATWOOT_VERSION=$CHATWOOT_VERSION"
  --build-arg "BASE_IMAGE=$BASE_IMAGE"
  --build-arg "ENABLED_MODS=$ENABLED_MODS"
)
if [[ "$NO_CACHE" == "true" ]]; then
  build_args+=(--no-cache)
fi

docker build "${build_args[@]}" -t "$IMAGE_NAME" -f Dockerfile.template .

echo ""
echo "============================================"
echo " BUILD OK"
echo "============================================"
echo " Imagen: $IMAGE_NAME"
echo ""

if [[ "$PUSH" == "true" ]]; then
  echo "Pusheando al registry..."
  docker push "$IMAGE_NAME"
  echo "Push completo."
fi

echo "Próximos pasos:"
echo "  1. Actualiza tu docker-compose.yml para usar esta imagen en AMBOS chatwoot Y sidekiq."
echo "  2. Si tu imagen es local (no la pusheaste), agrega 'pull_policy: never' a cada servicio."
echo "  3. Reinicia tu stack: docker compose up -d --force-recreate"

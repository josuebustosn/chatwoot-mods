# Ejemplo: trawi-full-stack

> Cómo Trawi (agencia de viajes) corre los 5 mods juntos en producción.

## Setup

Stack:
- Coolify para orquestación
- Traefik como reverse proxy
- PostgreSQL 17 + pgvector
- Redis para Sidekiq + cache
- Imagen Chatwoot base: `chatwoot/chatwoot:v4.12.0`
- Imagen modded: `chatwoot-trawi:v4.12.0-trawi` (construida con `build.sh`)

## Build de la imagen

```bash
./build.sh \
  --chatwoot-version v4.12.0 \
  --mods read-receipts,typing-indicator,audio-ptt-voice,link-previews,campaign-attribution \
  --image-name chatwoot-trawi:v4.12.0-trawi
```

Toma ~5-10 minutos (la mayoría del tiempo es `assets:precompile` por los overlays Vue del mod `campaign-attribution`).

## docker-compose.yml (extracto relevante)

Ver [`docker-compose.yml`](docker-compose.yml) — config completa.

Las partes críticas:

```yaml
services:
  chatwoot:
    image: 'chatwoot-trawi:v4.12.0-trawi'
    pull_policy: never  # ← OBLIGATORIO porque la imagen es local (no registry)
    # ... resto

  sidekiq:
    image: 'chatwoot-trawi:v4.12.0-trawi'  # ← misma imagen, OBLIGATORIO
    pull_policy: never
    labels:
      - 'traefik.enable=false'
    # ... resto
```

## Verificación post-deploy

```bash
# Sanity: los 5 mods cargaron
docker exec chatwoot ls /app/config/initializers/chatwoot_mods/
# → read_receipts.rb, typing_indicator.rb, audio_ptt_voice.rb, link_previews.rb, campaign_attribution.rb

# Sanity: ffmpeg presente
docker exec chatwoot which ffmpeg
# → /usr/bin/ffmpeg

# Sanity: jobs autoload-ables
docker exec chatwoot bundle exec rails runner 'puts Whatsapp::SendReadReceiptJob.queue_name'
# → low
docker exec chatwoot bundle exec rails runner 'puts Whatsapp::SendTypingIndicatorJob.queue_name'
# → low
```

## Tests E2E recomendados

Ver `mods/*/README.md` — cada mod tiene su sección de testing post-deploy. Recomendado correrlos en orden:

1. `link-previews` (más simple, validar que el rebuild no rompió básicos)
2. `read-receipts` (validar Sidekiq + Meta API)
3. `typing-indicator` (validar Sidekiq + Meta API)
4. `audio-ptt-voice` (validar ffmpeg + Net::HTTP multipart + Meta Media API)
5. `campaign-attribution` (validar frontend re-render + backend webhook parsing)

Si los 5 pasan → cutover OK, producción lista.

## Operación

- **Rollback rápido (5 min):** rebuild la imagen sin los mods que estén dando problemas, cambiar `image:` en compose, `docker compose up -d --force-recreate`.
- **Upgrade de Chatwoot:** repetir el build con `--chatwoot-version vX.Y.Z` nueva. Los mods se aplican on top automáticamente. Smoke test cada mod post-upgrade (ver matriz de compat).
- **Snapshot de seguridad:** antes de cualquier rebuild, snapshot del volume de PostgreSQL desde DigitalOcean (manual). Los mods no tocan DB pero el rebuild reinicia containers — si algo sale mal con un upgrade simultáneo, el snapshot da safety net.

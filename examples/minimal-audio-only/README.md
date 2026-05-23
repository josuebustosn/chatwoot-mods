# Ejemplo: minimal-audio-only

> Setup más mínimo posible — solo el mod `audio-ptt-voice`.

Ideal si tu único pain point con Chatwoot es que las notas de voz no llegan como burbuja PTT nativa. Este ejemplo construye una imagen 100% standard de Chatwoot v4.12.0 + el mod del fix de audios + ffmpeg.

## Build

```bash
./build.sh \
  --chatwoot-version v4.12.0 \
  --mods audio-ptt-voice \
  --image-name chatwoot-audio-fixed:v4.12.0
```

Toma ~3-5 minutos (sin overlays Vue → no requiere assets:precompile).

## docker-compose.yml

Ver [`docker-compose.yml`](docker-compose.yml).

Punto clave: aunque este mod NO tiene dependencias Sidekiq directas, sigue siendo recomendable que Sidekiq use la misma imagen porque el `SendReplyJob` upstream (que dispara el envío de attachments incluyendo audios) corre en Sidekiq y necesita ver la versión patcheada del `WhatsappCloudService`.

## Verificación post-deploy

```bash
# ffmpeg está
docker exec chatwoot which ffmpeg

# El initializer cargó
docker exec chatwoot ls /app/config/initializers/chatwoot_mods/audio_ptt_voice.rb

# Reproducir el bug + validar el fix
docker exec chatwoot bundle exec rails runner /opt/chatwoot-mods/mods/audio-ptt-voice/test-fix.rb
# (script de test viene con el mod, ver README del mod)
```

## Cuándo NO usar este ejemplo

Si tu Chatwoot recibe MUY pocas notas de voz (ej. solo texto), el problema que resuelve `audio-ptt-voice` puede no ser perceptible — no vale la pena el overhead operacional de mantener una imagen custom.

Para volumen significativo (>10 audios/día), el ROI es claro.

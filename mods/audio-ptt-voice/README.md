# Mod: `audio-ptt-voice`

> Todas las notas de voz que envían las asesoras desde Chatwoot (Safari/Chrome/móvil/desktop) llegan al cliente como **burbuja de voz nativa PTT en WhatsApp** — no como adjunto "documento" gris.

> **El mod más importante del repo.** Es el bug fix que motivó liberar este repo como OSS. Detalle del bug abajo.

## Qué hace

Chatwoot upstream (con PR #13613 aplicado) ya graba audios desde el browser y los envía a WhatsApp. Pero el resultado en el teléfono del cliente es inconsistente:

- **Audios desde Safari (iPhone Mac):** llegan como `.m4a` → Meta los rechaza como voice note → fallback a "documento" gris
- **Audios desde Chrome viejo:** llegan como `.webm` → mismo problema
- **Audios desde la app móvil:** llegan como `.m4a/.aac` → mismo problema
- **Audios desde Chrome desktop moderno:** llegan como `.ogg` opus → funcionan OK

**Este mod normaliza TODO a OGG opus PTT antes de enviar a Meta**, usando `ffmpeg` para convertir en runtime y `Net::HTTP::Post::Multipart` para subir a la Media API de WhatsApp.

## Por qué importa (el bug fix)

Trawi descubrió en 2026-05-23 que un porcentaje significativo de las notas de voz que las asesoras enviaban llegaban a los clientes como **documentos grises sin posibilidad de reproducir**. La fricción era enorme — clientes pidiendo el audio en formato distinto, asesoras teniendo que repetir info por texto, ventas perdidas.

**Root cause:** el código original usaba `HTTParty` para hacer el upload multipart a la WhatsApp Media API:

```ruby
HTTParty.post(
  "https://graph.facebook.com/v24.0/#{phone_id}/media",
  headers: { 'Authorization' => "Bearer #{api_key}" },
  multipart: true,
  body: {
    messaging_product: 'whatsapp',
    file: File.open(file_path),
    type: 'audio/ogg'
  }
)
```

Este patrón se ve correcto pero **HTTParty no serializa el binary del archivo correctamente** dentro del body multipart. Meta responde `(#100) The parameter file is required` — el archivo nunca se sube. El código original luego caía a un fallback que enviaba un link directo al MP3 raw marcado como voice, lo cual algunos teléfonos (iOS modernos) interpretan OK pero otros rechazan.

**Fix:** usar `Net::HTTP::Post::Multipart` con `UploadIO` (gem `multipart-post`, ya presente en el bundle de Chatwoot):

```ruby
require 'net/http/post/multipart'

req = Net::HTTP::Post::Multipart.new(
  uri.request_uri,
  'messaging_product' => 'whatsapp',
  'type' => 'audio/ogg',
  'file' => UploadIO.new(File.open(file_path), 'audio/ogg', 'voice.ogg')
)
```

Meta responde `200` con `{"id": "media_id_real"}`, y el audio llega como burbuja de voz nativa con waveform real.

**Validación del fix en producción Trawi:**
- 3 evidencias independientes — reproducción aislada en rails runner, 0 errores `#100` en Sidekiq post-fix, waveform real visible en WhatsApp del CTO
- 100% de los audios del bot de voz IA pasaron de "fallback MP3 link" a "OGG opus PTT nativo"
- Cero regresiones en otros flujos de WhatsApp

## Capa y dependencias

- **Capa:** Backend (Ruby)
- **Dependencias runtime:** **`ffmpeg`** (instalado vía `apk add ffmpeg` en el `Dockerfile.snippet`)
- **Gems Ruby:** `multipart-post` (YA en el bundle de Chatwoot — no requiere `Gemfile` cambio)
- **Sidekiq:** misma imagen recomendado (la conversión y upload corren async vía `SendReplyJob` upstream)
- **Archivos Chatwoot afectados:**
  - `app/services/whatsapp/providers/whatsapp_cloud_service.rb` (varios métodos modificados/agregados)

## Cómo funciona técnicamente

Flujo completo de un audio de la asesora:

1. **Asesora graba** audio desde Safari/Chrome/móvil → frontend Chatwoot lo sube como adjunto a un mensaje (`is_voice_message: true`).

2. **Sidekiq dispara `SendReplyJob`** → llama `WhatsappCloudService#send_message` → `send_attachment_message`.

3. **Detección de audio no-OGG:** `send_attachment_message` (mod-prepended) verifica si el adjunto es audio Y el content_type no es `audio/ogg`. Si no es OGG, llama `send_converted_voice_message`.

4. **Conversión vía ffmpeg:**
   ```ruby
   system('ffmpeg', '-y', '-i', input_file.path,
          '-ac', '1', '-c:a', 'libopus', '-b:a', '32k',
          output_file.path)
   ```
   - `-ac 1`: mono (mejor para voz)
   - `-c:a libopus`: codec opus
   - `-b:a 32k`: bitrate 32kbps (calidad voz, archivo pequeño)

5. **Upload a Meta Media API** vía `upload_media_to_whatsapp` (Net::HTTP+UploadIO, el fix del bug):
   ```
   POST https://graph.facebook.com/v24.0/{phone_id}/media
   multipart: file=voice.ogg, type=audio/ogg, messaging_product=whatsapp
   → {"id": "media_id"}
   ```

6. **Envío del mensaje** referenciando el media_id con `voice: true`:
   ```json
   {
     "messaging_product": "whatsapp",
     "to": "+58XXX",
     "type": "audio",
     "audio": { "id": "media_id", "voice": true }
   }
   ```

7. **Meta procesa** el OGG opus nativamente, extrae waveform, lo entrega como burbuja de voz al cliente.

Fallback graceful: si `ffmpeg` no está disponible o la conversión falla, se intenta el envío original (sin conversión). El mod no rompe nada — solo agrega un path de calidad cuando es posible.

## Testing post-deploy

Tres tipos de audio a probar (uno por device si es posible):

| Tipo | Origen | Pre-mod | Post-mod |
|------|--------|---------|----------|
| OGG opus | Chrome desktop moderno | ✓ Burbuja voz OK | ✓ Burbuja voz OK (sin tocar) |
| M4A | Safari iPhone/Mac | ✗ Documento gris | ✓ Burbuja voz nativa |
| WebM | Chrome viejo | ✗ Documento gris | ✓ Burbuja voz nativa |

Pasos:
1. La asesora graba un audio desde Safari iPhone (el caso más roto pre-mod).
2. Envía al inbox de un número de prueba.
3. **Esperado:** llega al cliente como burbuja de voz verde con waveform real (líneas onduladas), reproducible con un click.

**Diagnóstico del bug del fix:** si los audios llegan como burbuja de voz pero con **waveform plano (línea recta)** en el preview, el upload está cayendo al fallback MP3 — verifica que el mod realmente esté instalado:

```bash
docker exec chatwoot grep -c "Net::HTTP::Post::Multipart" \
  /app/app/services/whatsapp/providers/whatsapp_cloud_service.rb
```

Si retorna `0`, el mod no se aplicó. Si retorna `≥1`, el mod está, busca errores en Sidekiq:

```bash
docker exec chatwoot tail -f /app/log/sidekiq.log | grep -E '(media|UploadIO|Multipart)'
```

## Reproducción del bug (para validar fix en cualquier ambiente)

Script Ruby que reproduce el bug de HTTParty Y valida que el fix de Net::HTTP funciona:

```ruby
require 'httparty'

sample_path = "/tmp/test_voice_#{Time.now.to_i}.ogg"
system("ffmpeg -y -f lavfi -i anullsrc=r=16000:cl=mono -t 1 \
  -c:a libopus -b:a 32k #{sample_path} 2>/dev/null")

channel = Channel::Whatsapp.find_by(provider: 'whatsapp_cloud')
api_key = channel.provider_config['api_key']
phone_id = channel.provider_config['phone_number_id']

# TEST 1: código viejo (debe fallar #100)
res1 = HTTParty.post(
  "https://graph.facebook.com/v24.0/#{phone_id}/media",
  headers: { 'Authorization' => "Bearer #{api_key}" },
  multipart: true,
  body: { messaging_product: 'whatsapp', file: File.open(sample_path), type: 'audio/ogg' }
)
puts "TEST 1 (broken): #{res1.code} — #{res1.body[0..150]}"
# Esperado: 400 — "(#100) The parameter file is required"

# TEST 2: fix (debe devolver 200 + media_id)
require 'net/http/post/multipart'
uri = URI("https://graph.facebook.com/v24.0/#{phone_id}/media")
http = Net::HTTP.new(uri.host, uri.port); http.use_ssl = true
req = Net::HTTP::Post::Multipart.new(uri.request_uri,
  'messaging_product' => 'whatsapp',
  'type' => 'audio/ogg',
  'file' => UploadIO.new(File.open(sample_path), 'audio/ogg', 'voice.ogg'))
req['Authorization'] = "Bearer #{api_key}"
res2 = http.request(req)
puts "TEST 2 (fixed): #{res2.code} — #{res2.body[0..150]}"
# Esperado: 200 — {"id":"..."}

File.delete(sample_path)
```

Correr dentro del container:
```bash
docker cp test.rb chatwoot:/tmp/test.rb
docker exec chatwoot bundle exec rails runner /tmp/test.rb
```

## Compatibilidad

Ver [`compat.yml`](compat.yml).

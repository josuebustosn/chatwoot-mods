# Matriz de compatibilidad

> Estado de cada mod vs cada versión de Chatwoot.

## Leyenda

| Símbolo | Significado |
|---------|-------------|
| ✅ `tested` | Verificado en producción o smoke test explícito |
| 🟡 `expected` | La firma de los métodos upstream no cambió, pero no se hizo smoke test |
| ❌ `untested` | No verificado — podría romper |
| ⛔ `broken` | Verificado roto en esta versión, fix conocido pendiente |

## Tabla global

| Mod | v4.12.0 | v4.11.x | v4.10.x | v4.9.x | v5.x.x |
|-----|---------|---------|---------|--------|--------|
| `link-previews` | ✅ tested | 🟡 expected | 🟡 expected | ❌ untested | ❌ untested |
| `read-receipts` | ✅ tested | 🟡 expected | 🟡 expected | ❌ untested | ❌ untested |
| `typing-indicator` | ✅ tested | 🟡 expected | 🟡 expected | ❌ untested | ❌ untested |
| `audio-ptt-voice` | ✅ tested | 🟡 expected | 🟡 expected | ❌ untested | ❌ untested |
| `campaign-attribution` | ✅ tested | 🟡 expected | ❌ untested | ❌ untested | ❌ untested |

## Notas por mod

### `link-previews`
- Cambio trivial (1 línea en `send_text_message`). El método no ha cambiado en versiones recientes.
- Confianza alta para `v4.10+`.

### `read-receipts`
- Depende de los métodos `update_last_seen`, `phone_id_path`, y `api_headers` — todos estables hace ~2 años.
- Confianza alta para `v4.10+`.
- **CUIDADO en upgrade:** si upstream cambia el throttling de `update_last_seen` (ej. agrega checks nuevos), nuestro override podría perder ese throttling. Re-check del override post-upgrade.

### `typing-indicator`
- Depende del payload `typing_indicator: { type: 'text' }` que requiere WhatsApp Cloud API v17+. Esto está garantizado en cualquier Chatwoot >= v4.10.
- Sub-feature pendiente (typing on audio recording) NO está en v0.1.0.

### `audio-ptt-voice`
- Depende del PR #13613 upstream estar mergeado (audio recording desde browser). Mergeado en v4.12.
- Para versiones anteriores a v4.12, el PR no está → no hay audios desde browser → este mod no aplica.
- El bug de HTTParty multipart aplica a **todas** las versiones que usan ese patrón. Si Chatwoot upstream eventualmente cambia el upload a Net::HTTP nativo o Faraday, este mod se vuelve no-op (lo que es OK — el `super` seguirá funcionando).

### `campaign-attribution`
- Backend depende de `Whatsapp::IncomingMessageServiceHelpers` y `Whatsapp::IncomingMessageBaseService`. Ambos estables.
- **Frontend depende de varios paths:** si Chatwoot reorganiza `components-next/message/bubbles/` o `routes/dashboard/conversation/ContactPanel.vue`, los overlays no aplicarán y hay que re-mergear manualmente.
- Recomendado smoke test post-upgrade del frontend (visual check de sidebar y burbuja del mensaje con referral).

## Compatibilidad entre mods (composición)

Todos los mods son **mutuamente independientes** — no hay imports cruzados. Pueden activarse en cualquier combinación.

Detalles:
- `read-receipts` + `typing-indicator` comparten 2 archivos Chatwoot (`whatsapp_cloud_service.rb` y `conversations_controller.rb`) pero cada mod prepende SU propio módulo, así que componen limpio sin colisión.
- `audio-ptt-voice` + `link-previews` comparten `whatsapp_cloud_service.rb` (distintos métodos), composición limpia.
- `campaign-attribution` toca archivos backend y frontend que NINGÚN otro mod toca → no hay riesgo de colisión.

## Cómo reportar un upgrade roto

Si hacés upgrade de Chatwoot a una versión nueva y un mod rompe:

1. Identifica el mod específico (deshabilita uno por uno hasta encontrar el culpable)
2. Mira los logs del container: `docker logs chatwoot | grep chatwoot-mods`
3. Abre un issue en el repo de chatwoot-mods con:
   - Versión Chatwoot
   - Mod afectado
   - Stack trace o mensaje de error
   - Si conoces el cambio upstream (ej. "Chatwoot v4.13 renombró `update_last_seen` a `mark_as_seen`"), inclúyelo

PRs welcome para actualizar la matriz cuando confirmes una versión nueva funcionando.

# Mod: `typing-indicator`

> Cuando una asesora escribe en la caja de chat de Chatwoot, el indicador **"escribiendo..."** aparece en el teléfono del cliente.

## Qué hace

Chatwoot upstream tiene un sistema interno de typing events (entre agentes en el dashboard) pero **no propaga** ese estado al canal externo. Cuando la asesora escribe, el cliente no ve nada — solo recibe el mensaje cuando termina de tipear y aprieta enviar.

Este mod cierra el loop: cuando la asesora empieza a tipear, se envía `typing_indicator: { type: 'text' }` a la WhatsApp Cloud API, que pinta "escribiendo..." en el teléfono del cliente. El indicador desaparece automáticamente después de 25 segundos (lifespan que define Meta), o cuando llega el mensaje real.

## Por qué importa

UX percibido. El indicador "escribiendo..." es la señal universal de "te estoy atendiendo, dame un segundo". Sin esto, hay silencio entre que el cliente pregunta y la asesora responde — y los segundos se sienten eternos en una conversación de venta.

Combina muy bien con [`read-receipts`](../read-receipts/): tics azules + "escribiendo..." = el cliente sabe que está siendo atendido en tiempo real.

## Capa y dependencias

- **Capa:** Backend (Ruby) — el typing en respuesta a escritura en la caja de chat funciona inmediatamente con solo este mod
- **Dependencias runtime:** Ninguna
- **Sidekiq:** **OBLIGATORIO usar la misma imagen** — encola jobs en `:low`
- **Archivos Chatwoot afectados:**
  - `app/services/whatsapp/providers/whatsapp_cloud_service.rb` (método `send_typing_indicator` agregado)
  - `app/controllers/api/v1/accounts/conversations_controller.rb` (método `toggle_typing_status` modificado + helper)
- **Archivo nuevo agregado:** `app/jobs/whatsapp/send_typing_indicator_job.rb`

## Cómo funciona técnicamente

1. **Frontend Chatwoot (sin cambios):** Cuando la asesora empieza a tipear en el chat box, el frontend hace `POST .../conversations/:id/toggle_typing_status` con `{typing_status: 'on'}`.

2. **Controller (mod):** El handler de `toggle_typing_status` se reabre vía `prepend`. Si `typing_status == 'on'` y NO es nota privada, encolamos `Whatsapp::SendTypingIndicatorJob`.

3. **Job (mod):** El job carga el canal, encuentra el `source_id` (wamid) del último mensaje incoming, y llama `channel.provider_service.send_typing_indicator(source_id)`.

4. **Service (mod):** Hace `POST` al endpoint de mensajes con:

   ```json
   {
     "messaging_product": "whatsapp",
     "status": "read",
     "message_id": "wamid.XXXXX",
     "typing_indicator": { "type": "text" }
   }
   ```

5. **Meta entrega:** "escribiendo..." aparece en el teléfono del cliente.

Fire-and-forget. Sin reintentos (typing es efímero — si falla, se pierde, no vale la pena reencolar).

## Sub-feature pendiente para v0.2.0

El mod actual cubre **typing on text typing** (asesora escribe en el chat box). Falta cubrir **typing on audio recording** (asesora pulsa el botón de grabar audio → cliente ve "escribiendo..." aunque la asesora no esté tipeando texto).

La implementación backend del segundo caso es trivial (el mismo job, mismo payload), pero requiere editar dos componentes Vue:
- `AudioRecorder.vue` → emit `typing-on` cuando se inicia grabación, `typing-off` cuando se detiene
- `ReplyBox.vue` → handlers `@typing-on` / `@typing-off` que llamen al toggle endpoint

Estos overlays Vue no están incluidos en v0.1.0. PRs bienvenidos.

## Testing post-deploy

1. Desde otro número, enviar un mensaje WhatsApp al inbox de Chatwoot.
2. La asesora abre la conversación y empieza a tipear en la caja de chat (sin enviar).
3. **Esperado:** en el teléfono del cliente, debajo del nombre del contacto WhatsApp, aparece "escribiendo..." en ~1-2 segundos.
4. La asesora deja de tipear. El indicador desaparece automáticamente en ~25 segundos (lifespan de Meta) o cuando llega el mensaje real.

Si no aparece:
- Verificar logs de Sidekiq: `docker logs <sidekiq> | grep SendTypingIndicator`
- Verificar que el toggle endpoint upstream se llame correctamente: `curl ... POST .../toggle_typing_status -d 'typing_status=on'`

## Compatibilidad

Ver [`compat.yml`](compat.yml).

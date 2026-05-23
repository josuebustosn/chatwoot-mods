# Mod: `read-receipts`

> Cuando una asesora abre la conversación en Chatwoot y lee un mensaje del cliente, los **tics azules** aparecen en el teléfono del cliente.

## Qué hace

Chatwoot upstream NO marca como "leído" en WhatsApp cuando la asesora abre la conversación. Para el cliente, su mensaje sigue mostrándose con un solo tic gris ("entregado pero no leído"), aunque la asesora ya lo haya visto y respondido.

Este mod cierra ese loop: cuando la asesora abre la conversación con mensajes no leídos, se envía `status: read` a la WhatsApp Cloud API, lo que pinta los tics azules en el teléfono del cliente.

## Por qué importa

UX y confianza. Los tics azules son un señal universal de "tu mensaje fue visto". Sin ellos, los clientes piensan que están siendo ignorados, escriben de nuevo, o pierden confianza. En una agencia con tráfico alto, esto es la diferencia entre 1 cliente sentirse atendido vs 1 cliente reescribiendo "hola? sigues ahí?".

Es además compliance implícito con las expectativas de WhatsApp Business como canal serio.

## Capa y dependencias

- **Capa:** Backend (Ruby only)
- **Dependencias runtime:** Ninguna
- **Sidekiq:** **OBLIGATORIO usar la misma imagen** — este mod encola jobs en la cola `:low`. Si Sidekiq corre upstream sin el mod, los jobs fallan con `NameError: uninitialized constant Whatsapp::SendReadReceiptJob`.
- **Archivos Chatwoot afectados:**
  - `app/services/whatsapp/providers/whatsapp_cloud_service.rb` (método `send_read_receipt` agregado)
  - `app/controllers/api/v1/accounts/conversations_controller.rb` (método `update_last_seen` modificado + helper agregado)
- **Archivo nuevo agregado:** `app/jobs/whatsapp/send_read_receipt_job.rb`

## Cómo funciona técnicamente

1. **Frontend (sin cambios):** Cuando la asesora abre una conversación en Chatwoot, el frontend hace `POST /api/v1/accounts/:account_id/conversations/:id/update_last_seen`.

2. **Controller (mod):** El handler de `update_last_seen` se reabre vía `prepend`. Si la conversación pertenece a un inbox WhatsApp Cloud Y hay mensajes incoming sin leer, encolamos `Whatsapp::SendReadReceiptJob`.

3. **Job (mod):** El job carga el canal, encuentra el `source_id` (wamid) del último mensaje incoming, y llama `channel.provider_service.send_read_receipt(source_id)`.

4. **Service (mod):** El método `send_read_receipt` hace `POST` al endpoint de mensajes de WhatsApp Cloud con:

   ```json
   {
     "messaging_product": "whatsapp",
     "status": "read",
     "message_id": "wamid.XXXXX"
   }
   ```

5. **Meta entrega:** Los tics azules aparecen en el teléfono del cliente.

Todo es **fire-and-forget**. Si Meta falla, se loggea pero no bloquea a la asesora.

## Throttling

El controller upstream tiene throttling propio para `update_last_seen` (limita escrituras DB a 1/hora cuando no hay mensajes no leídos). Este mod respeta ese throttling — solo enviamos read receipt si hay mensajes no leídos genuinos.

## Testing post-deploy

1. Desde otro número (no la asesora), enviar un mensaje WhatsApp al inbox de Chatwoot. Confirmar que aparece como "no leído" en el panel de Chatwoot.
2. En el teléfono que envió el mensaje, mirar los tics: deben estar grises (un solo tic gris = enviado, dos grises = entregado).
3. En Chatwoot, la asesora abre esa conversación.
4. **Esperado:** en el teléfono que envió el mensaje, los tics cambian a azules en ~1-2 segundos.

Si no cambian:
- Verificar logs de Sidekiq: `docker logs <sidekiq> | grep SendReadReceipt`
- Verificar que `:low` esté en `config/sidekiq.yml` (debería; Chatwoot upstream la incluye)
- Verificar que la cuenta de WhatsApp Business tenga los toggles "Read Receipts" habilitados en Meta Business Manager (en algunos países viene off por default)

## Compatibilidad

Ver [`compat.yml`](compat.yml).

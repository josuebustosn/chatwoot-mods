# Mod: `campaign-attribution`

> Captura los datos de anuncios **Click-To-WhatsApp (CTWA)** que envía Meta en el webhook cuando un cliente llega a tu WhatsApp desde un anuncio en Facebook/Instagram. Los muestra en la burbuja del mensaje y en una sección dedicada del sidebar de la conversación.

## Qué hace

Cuando un cliente hace click en un anuncio de Meta con Click-To-WhatsApp, Meta envía un payload extra en el webhook con datos del anuncio: `headline`, `body`, `imageUrl`, `sourceId`, `sourceType` (ad/post), `mediaType`, `sourceUrl`. Si el anuncio era de catálogo, también incluye `catalogId` y `productRetailerId`.

Chatwoot upstream **descarta** estos datos al procesar el webhook. La conversación se crea sin contexto del anuncio que la generó.

Este mod:
1. **Captura el referral data** en el message content_attributes Y en las additional_attributes de la conversación (raw hash de Meta — future-proof contra nuevos campos)
2. **Renderiza la tarjeta del anuncio** en la burbuja del primer mensaje (imagen + headline + body + link al ad)
3. **Agrega una sección "Referido de WhatsApp"** en el sidebar de la conversación con los mismos datos + IDs del anuncio/catálogo/producto

## Por qué importa

Para una agencia que invierte en Meta Ads (CTWA), saber QUÉ anuncio generó CADA conversación es **fundamental para atribuir revenue** y optimizar gasto. Sin este mod, las conversaciones llegan "anónimas" desde el punto de vista de marketing — no se puede correlacionar inversión publicitaria con ventas.

Con este mod:
- Las asesoras saben de qué paquete vino el cliente antes de leer el primer mensaje
- BI/marketing puede agrupar conversaciones por `sourceId` (ad ID) y calcular conversion rate por creativa
- Catalog ads se trackean a nivel producto (ej. "qué porcentaje de leads de Cancún convirtieron a ventas?")

## Capa y dependencias

- **Capa:** Backend (Ruby) + Frontend (Vue)
- **Dependencias runtime:** Ninguna
- **Sidekiq:** misma imagen recomendado (procesamiento del webhook puede correr en sidekiq según config)
- **Archivos Chatwoot afectados:**
  - Backend:
    - `app/services/whatsapp/incoming_message_service_helpers.rb` (módulo monkey-patcheado con 3 helpers nuevos)
    - `app/services/whatsapp/incoming_message_base_service.rb` (clase con 2 métodos override + 1 método nuevo)
  - Frontend (overlay completo):
    - `app/javascript/dashboard/components-next/message/bubbles/WhatsAppReferral.vue` (NUEVO)
    - `app/javascript/dashboard/components-next/message/bubbles/Text/Index.vue` (renderiza referral arriba del texto)
    - `app/javascript/dashboard/routes/dashboard/conversation/ContactPanel.vue` (agrega sección sidebar)
    - `app/javascript/dashboard/components/Accordion/AccordionItem.vue` (agrega prop `disabled`)
    - `app/javascript/dashboard/composables/useUISettings.js` (agrega `whatsapp_referral` a sidebar items)
  - Locales: agrega keys `COMPONENTS.WHATSAPP_REFERRAL.*` y `CONVERSATION_SIDEBAR.ACCORDION.WHATSAPP_REFERRAL` a EN/ES/PT_BR

## Cómo funciona técnicamente

### Backend

1. **Webhook llega** a `Whatsapp::IncomingMessageBaseService#process_messages` desde Meta.
2. **Extracción del referral** (mod): `message_content_attrs(message)` y `message_referral_attrs(message)` extraen `message[:referral]` y `message.dig(:context, :referred_product)` si están presentes.
3. **Persistencia en la conversación** (mod): al crear/actualizar la conversación, `additional_attributes` recibe `whatsapp_referral` y `whatsapp_referred_product` (raw hashes).
4. **Persistencia en el mensaje** (mod): los content_attributes del primer mensaje incluyen los mismos datos.
5. **Update si llega referral nuevo** (mod): `update_conversation_referral_if_applicable` reemplaza claves stale del referral viejo y mergea las nuevas (sigue el pattern del PR de Konko AI #19).

### Frontend

1. **Burbuja del mensaje:** `Text/Index.vue` chequea `contentAttributes.whatsappReferral` y, si existe, renderiza `<WhatsAppReferral />` arriba del contenido del mensaje (con border separador).
2. **Sidebar:** `ContactPanel.vue` agrega un nuevo item `whatsapp_referral` que se registra automáticamente en el orden de items (`useUISettings.js`). El `AccordionItem` queda en estado `disabled: true` (collapsed, grayed) si la conversación no tiene referral data — útil para mantener layout consistente.

### Estructura del payload Meta (referencia)

```json
{
  "referral": {
    "source_url": "https://fb.me/...",
    "source_type": "ad",
    "source_id": "1234567890",
    "headline": "Cancún 4 días desde $599",
    "body": "Reserva ya, paga al viajar",
    "media_type": "image",
    "image_url": "https://scontent.fbcdn.net/...",
    "thumbnail_url": "https://scontent.fbcdn.net/..."
  },
  "context": {
    "referred_product": {
      "catalog_id": "abc123",
      "product_retailer_id": "trawi_cancun_2026"
    }
  }
}
```

Almacenamos el hash crudo en lugar de extraer keys individuales — si Meta agrega campos nuevos (como `wa_phone_id`, `entry_point_data`, etc.), aparecen automáticamente sin tener que actualizar el mod.

## Testing post-deploy

1. **Setup mínimo:**
   - Tener una WhatsApp Business cuenta con CTWA habilitado
   - Crear un anuncio Click-To-WhatsApp en Meta Ads Manager (`destination = WhatsApp`)
   - Activarlo con presupuesto pequeño ($1-2)

2. **Probar:**
   - Encontrar el anuncio en Facebook/Instagram (o auto-ad-preview)
   - Hacer click en el botón de WhatsApp del anuncio
   - Escribir un mensaje al inbox de Trawi

3. **Esperado:**
   - En la lista de conversaciones, aparece la nueva conversación
   - En la burbuja del primer mensaje del cliente, aparece arriba la **tarjeta del anuncio** (imagen + headline + body + link "Ver fuente")
   - En el sidebar derecho, aparece la sección **"Referido de WhatsApp"** con la misma data + IDs

4. **Verificar persistencia:**
   ```sql
   SELECT additional_attributes FROM conversations WHERE id = <conv_id>;
   -- Debería tener whatsapp_referral con los datos del ad
   ```

## Compatibilidad

Ver [`compat.yml`](compat.yml).

## Limitaciones conocidas

- **Catalog data** depende de que el anuncio sea de tipo Catalog Ad. Anuncios CTWA de tipo "image/video" no envían `referred_product`.
- **Update del referral:** si la misma conversación recibe múltiples mensajes desde distintos anuncios (raro pero posible), guardamos el último referral (los anteriores se descartan).
- **PT_BR locales:** la traducción se agrega "best effort" — si tu Chatwoot deshabilita PT_BR, el merge se skipea limpiamente.

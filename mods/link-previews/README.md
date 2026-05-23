# Mod: `link-previews`

> **El mod más simple del repo.** Una sola línea de cambio. Ideal como primer ejemplo para entender cómo funciona el sistema.

## Qué hace

Cuando una asesora envía un mensaje con una URL, WhatsApp renderiza el preview rico del link (imagen, título, descripción) en vez de mostrar la URL como texto plano.

**Comparación visual:**

| Sin el mod | Con el mod |
|------------|------------|
| Cliente ve solo `https://trawi.net/paquete-cancun` como texto | Cliente ve tarjeta con imagen del paquete + título + descripción |

## Por qué importa

WhatsApp soporta link previews nativos pero Chatwoot upstream no los activa al enviar texto. El default upstream es `preview_url: false`. Este mod cambia el default a `true`.

Para una agencia que envía constantemente links de paquetes, vuelos, hoteles, etc., esto cambia drásticamente cómo se ven los mensajes en el teléfono del cliente — más profesional, más click-through.

## Capa y dependencias

- **Capa:** Backend (Ruby)
- **Dependencias runtime:** Ninguna
- **Archivos Chatwoot afectados:** `app/services/whatsapp/providers/whatsapp_cloud_service.rb` (método `send_text_message`)
- **Método monkey-patcheado:** `Whatsapp::Providers::WhatsappCloudService#send_text_message`

## Cómo funciona técnicamente

Chatwoot upstream construye el payload así:

```ruby
body: {
  messaging_product: 'whatsapp',
  context: whatsapp_reply_context(message),
  to: phone_number,
  text: { body: message.outgoing_content },
  type: 'text'
}.to_json
```

Nuestro mod cambia `text:` para incluir `preview_url: true`:

```ruby
text: { body: message.outgoing_content, preview_url: true }
```

Eso es todo. WhatsApp Cloud API hace el resto (scrapea el primer URL del body, genera el preview, lo adjunta al mensaje).

## Testing post-deploy

1. Desde la asesora en Chatwoot, enviar a un número de prueba un mensaje con una URL:

   ```
   Hola, mira este paquete: https://trawi.net/paquetes/cancun-marzo
   ```

2. Abrir WhatsApp en el teléfono del cliente.

3. **Esperado:** el mensaje muestra una tarjeta con la imagen Open Graph del paquete + título + breve descripción, además del texto del mensaje.

4. **Si no aparece preview:** verificar que la URL destino tenga tags Open Graph (`<meta property="og:image">`, `<meta property="og:title">`). El mod solo activa el feature en WhatsApp — el contenido del preview viene de los meta tags del site.

## Compatibilidad

Ver [`compat.yml`](compat.yml).

## Limitaciones conocidas

- WhatsApp solo previsualiza la **primera** URL del mensaje. Si pones varias, solo la primera tendrá preview.
- Si la URL no tiene meta tags Open Graph, el preview puede quedar feo o no aparecer.
- El preview depende del cache de Meta — la primera vez que se envía un link nuevo puede tardar unos segundos en generarse del lado de WhatsApp.

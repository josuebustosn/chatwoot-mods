# =============================================================================
# Mod chatwoot-mods: link-previews
#
# Hace que los mensajes de texto que envían las asesoras tengan
# `preview_url: true`, lo cual activa los rich link previews de WhatsApp
# para cualquier URL en el body.
#
# Patrón: Module#prepend sobre Whatsapp::Providers::WhatsappCloudService.
# Solo se sobrescribe send_text_message — los demás métodos llegan
# inalterados a través del super.
# =============================================================================

module ChatwootMods
  module LinkPreviews
    private

    def send_text_message(phone_number, message)
      response = HTTParty.post(
        "#{phone_id_path}/messages",
        headers: api_headers,
        body: {
          messaging_product: 'whatsapp',
          context: whatsapp_reply_context(message),
          to: phone_number,
          text: { body: message.outgoing_content, preview_url: true },
          type: 'text'
        }.to_json
      )

      process_response(response, message)
    end
  end
end

Rails.application.config.to_prepare do
  Whatsapp::Providers::WhatsappCloudService.prepend(ChatwootMods::LinkPreviews)
end

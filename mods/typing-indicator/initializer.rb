# =============================================================================
# Mod chatwoot-mods: typing-indicator
#
# Cuando una asesora escribe en la caja de chat de Chatwoot, "escribiendo..."
# aparece en el teléfono del cliente WhatsApp.
#
# Patrón: dos prepends —
#   - ChatwootMods::TypingIndicator::ServiceMethods → WhatsappCloudService
#   - ChatwootMods::TypingIndicator::ControllerMethods → ConversationsController
#
# Y una clase Job en lib/jobs/whatsapp/send_typing_indicator_job.rb que se
# copia a app/jobs/whatsapp/ durante el build.
# =============================================================================

module ChatwootMods
  module TypingIndicator
    # ---- Lo que se prependa a Whatsapp::Providers::WhatsappCloudService ----
    module ServiceMethods
      # Envía typing indicator a WhatsApp para que el cliente vea "escribiendo...".
      # Fire-and-forget: typing es efímero, errores se loggean y se descartan.
      def send_typing_indicator(message_source_id)
        return if message_source_id.blank?

        HTTParty.post(
          "#{phone_id_path}/messages",
          headers: api_headers,
          body: {
            messaging_product: 'whatsapp',
            status: 'read',
            message_id: message_source_id,
            typing_indicator: { type: 'text' }
          }.to_json
        )
      rescue StandardError => e
        Rails.logger.error "[chatwoot-mods/typing-indicator] failed for #{message_source_id}: #{e.message}"
      end
    end

    # ---- Lo que se prependa a Api::V1::Accounts::ConversationsController ----
    module ControllerMethods
      def toggle_typing_status
        typing_status_manager = ::Conversations::TypingStatusManager.new(@conversation, Current.user, params)
        typing_status_manager.toggle_typing_status

        # Solo enviar typing a WhatsApp al inicio (typing_status='on') y no en notas privadas
        if params[:typing_status] == 'on' && !params[:is_private]
          send_whatsapp_typing_if_applicable
        end

        head :ok
      end

      private

      def send_whatsapp_typing_if_applicable
        return unless @conversation.inbox.channel_type == 'Channel::Whatsapp'
        return unless @conversation.inbox.channel.provider == 'whatsapp_cloud'

        last_incoming = @conversation.messages.incoming.where.not(source_id: nil).last
        return if last_incoming.blank?

        Whatsapp::SendTypingIndicatorJob.perform_later(
          @conversation.inbox.channel.id,
          last_incoming.source_id
        )
      rescue StandardError => e
        Rails.logger.error "[chatwoot-mods/typing-indicator] failed to queue: #{e.message}"
      end
    end
  end
end

Rails.application.config.to_prepare do
  Whatsapp::Providers::WhatsappCloudService.prepend(ChatwootMods::TypingIndicator::ServiceMethods)
  Api::V1::Accounts::ConversationsController.prepend(ChatwootMods::TypingIndicator::ControllerMethods)
end

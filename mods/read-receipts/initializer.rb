# =============================================================================
# Mod chatwoot-mods: read-receipts
#
# Cuando una asesora abre una conversación de WhatsApp en Chatwoot, los tics
# azules aparecen en el teléfono del cliente.
#
# Patrón: dos prepends —
#   - ChatwootMods::ReadReceipts::ServiceMethods → WhatsappCloudService
#   - ChatwootMods::ReadReceipts::ControllerMethods → ConversationsController
#
# Y una clase nueva (Sidekiq job) en lib/jobs/whatsapp/send_read_receipt_job.rb
# que se copia a app/jobs/whatsapp/ durante el build.
# =============================================================================

module ChatwootMods
  module ReadReceipts
    # ---- Lo que se prependa a Whatsapp::Providers::WhatsappCloudService ----
    module ServiceMethods
      # Envía mark_read a WhatsApp para que el cliente vea los tics azules.
      # Fire-and-forget: errores se loggean pero no rompen el workflow.
      def send_read_receipt(message_source_id)
        return if message_source_id.blank?

        HTTParty.post(
          "#{phone_id_path}/messages",
          headers: api_headers,
          body: {
            messaging_product: 'whatsapp',
            status: 'read',
            message_id: message_source_id
          }.to_json
        )
      rescue StandardError => e
        Rails.logger.error "[chatwoot-mods/read-receipts] failed for #{message_source_id}: #{e.message}"
      end
    end

    # ---- Lo que se prependa a Api::V1::Accounts::ConversationsController ----
    module ControllerMethods
      def update_last_seen
        # Solo nos metemos si hay mensajes no leídos legítimos.
        # Respetamos el throttling upstream (1 escritura DB por hora cuando no hay no-leídos).
        if assignee? && @conversation.assignee_unread_messages.any?
          send_whatsapp_read_receipt_if_applicable
          return update_last_seen_on_conversation(DateTime.now.utc, true)
        end

        if !assignee? && @conversation.unread_messages.any?
          send_whatsapp_read_receipt_if_applicable
          return update_last_seen_on_conversation(DateTime.now.utc, false)
        end

        # Sin mensajes no leídos: throttling upstream
        return unless should_update_last_seen?

        update_last_seen_on_conversation(DateTime.now.utc, assignee?)
      end

      private

      def send_whatsapp_read_receipt_if_applicable
        return unless @conversation.inbox.channel_type == 'Channel::Whatsapp'
        return unless @conversation.inbox.channel.provider == 'whatsapp_cloud'

        last_incoming = @conversation.messages.incoming.where.not(source_id: nil).last
        return if last_incoming.blank?

        Whatsapp::SendReadReceiptJob.perform_later(
          @conversation.inbox.channel.id,
          last_incoming.source_id
        )
      rescue StandardError => e
        Rails.logger.error "[chatwoot-mods/read-receipts] failed to queue: #{e.message}"
      end
    end
  end
end

Rails.application.config.to_prepare do
  Whatsapp::Providers::WhatsappCloudService.prepend(ChatwootMods::ReadReceipts::ServiceMethods)
  Api::V1::Accounts::ConversationsController.prepend(ChatwootMods::ReadReceipts::ControllerMethods)
end

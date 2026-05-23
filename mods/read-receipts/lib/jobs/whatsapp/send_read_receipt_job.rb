# chatwoot-mods: clase Job para read-receipts
#
# Sidekiq job que dispara el send_read_receipt sobre el provider WhatsApp.
# Fire-and-forget con 2 reintentos cortos (errores de red transientes).
class Whatsapp::SendReadReceiptJob < ApplicationJob
  queue_as :low
  retry_on StandardError, wait: 5.seconds, attempts: 2

  def perform(channel_id, message_source_id)
    channel = Channel::Whatsapp.find_by(id: channel_id)
    return if channel.blank?

    channel.provider_service.send_read_receipt(message_source_id)
  end
end

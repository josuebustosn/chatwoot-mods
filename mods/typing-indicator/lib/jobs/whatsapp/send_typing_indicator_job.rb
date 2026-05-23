# chatwoot-mods: clase Job para typing-indicator
#
# Sidekiq job fire-and-forget. discard_on StandardError porque typing es
# efímero (25s de lifespan en Meta) — reencolar no aporta valor.
class Whatsapp::SendTypingIndicatorJob < ApplicationJob
  queue_as :low
  discard_on StandardError

  def perform(channel_id, message_source_id)
    channel = Channel::Whatsapp.find_by(id: channel_id)
    return if channel.blank?

    channel.provider_service.send_typing_indicator(message_source_id)
  end
end

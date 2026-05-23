# =============================================================================
# Mod chatwoot-mods: campaign-attribution
#
# Captura los datos del anuncio CTWA (Click-To-WhatsApp) que Meta envía en el
# webhook y los almacena en additional_attributes de la conversación + content
# attributes del mensaje.
#
# Patrón: dos prepends —
#   - ChatwootMods::CampaignAttribution::Helpers → IncomingMessageServiceHelpers
#   - ChatwootMods::CampaignAttribution::BaseService → IncomingMessageBaseService
#
# Sigue el patrón del PR de Konko AI #19 (.except().merge() para limpiar
# referrals viejos en convs reused).
# =============================================================================

module ChatwootMods
  module CampaignAttribution
    # ---- Lo que se prependa a Whatsapp::IncomingMessageServiceHelpers ----
    module Helpers
      def conversation_params
        base = super
        # Agregar referral attrs cuando se crea la conv
        referral_attrs = message_referral_attrs(messages_data&.first).compact
        base[:additional_attributes] = referral_attrs if referral_attrs.present?
        base
      end

      # Build content_attributes para el mensaje, incluyendo referral data
      def message_content_attrs(message)
        content_attrs = {}
        content_attrs[:in_reply_to_external_id] = @in_reply_to_external_id if @in_reply_to_external_id.present?
        content_attrs[:external_echo] = true if outgoing_echo

        # Raw referral + referred_product en el mensaje
        referral = message[:referral]
        content_attrs[:whatsapp_referral] = referral if referral.present?

        referred_product = message.dig(:context, :referred_product)
        content_attrs[:whatsapp_referred_product] = referred_product if referred_product.present?

        content_attrs
      end

      # Extrae attrs para almacenar a nivel conversación.
      # Retorna hash crudo de Meta (future-proof — campos nuevos aparecen solos).
      def message_referral_attrs(message)
        return {} if message.blank?

        attrs = {}
        attrs[:whatsapp_referral] = message[:referral] if message[:referral].present?
        attrs[:whatsapp_referred_product] = message.dig(:context, :referred_product) if message.dig(:context, :referred_product).present?
        attrs
      end
    end

    # ---- Lo que se prependa a Whatsapp::IncomingMessageBaseService ----
    module BaseService
      def create_message(message, source_id: nil)
        content_attrs = message_content_attrs(message)

        @message = @conversation.messages.build(
          content: message_content(message),
          account_id: @inbox.account_id,
          inbox_id: @inbox.id,
          message_type: outgoing_echo ? :outgoing : :incoming,
          status: outgoing_echo ? :delivered : :sent,
          sender: outgoing_echo ? nil : @contact,
          source_id: (source_id || message[:id]).to_s,
          content_attributes: content_attrs
        )
      end

      private

      def process_messages
        return if unprocessable_message_type?(message_type)
        return if find_message_by_source_id(messages_data.first[:id])
        return unless lock_message_source_id!

        set_contact
        return unless @contact

        ActiveRecord::Base.transaction do
          set_conversation
          update_conversation_referral_if_applicable
          create_messages
        end
      end

      # Si llega un referral en un mensaje nuevo de una conv existente, actualizar.
      # Limpia keys stale (.except) antes de mergear las nuevas.
      def update_conversation_referral_if_applicable
        referral_attrs = message_referral_attrs(messages_data&.first)
        referral_attrs_compact = referral_attrs.compact
        return if referral_attrs_compact.blank?

        current_attrs = @conversation.additional_attributes || {}
        updated_attrs = current_attrs.except(*referral_attrs.keys.map(&:to_s)).merge(referral_attrs_compact)
        @conversation.update!(additional_attributes: updated_attrs)
      end
    end
  end
end

Rails.application.config.to_prepare do
  Whatsapp::IncomingMessageServiceHelpers.prepend(ChatwootMods::CampaignAttribution::Helpers) if defined?(Whatsapp::IncomingMessageServiceHelpers)
  Whatsapp::IncomingMessageBaseService.prepend(ChatwootMods::CampaignAttribution::BaseService)
end

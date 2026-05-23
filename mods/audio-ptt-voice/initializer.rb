# =============================================================================
# Mod chatwoot-mods: audio-ptt-voice
#
# Todas las notas de voz se envían a WhatsApp como OGG opus PTT nativo,
# normalizando audios desde Safari (.m4a), Chrome viejo (.webm), etc.
# Incluye el fix del bug HTTParty multipart (ver README §Por qué importa).
#
# Patrón: Module#prepend sobre Whatsapp::Providers::WhatsappCloudService.
# El módulo redefine los siguientes métodos:
#   - send_attachment_message (override público — agrega path de conversión)
#   - voice_message? (override privado — agentes solo envían audio como voz)
#   - normalize_opus_content_type (nuevo — fix Marcel gem audio/opus → audio/ogg)
#   - build_attachment_content (override — agrega type_content['voice'] = true)
#   - send_converted_voice_message (nuevo — orquesta conversión + upload + envío)
#   - upload_media_to_whatsapp (nuevo — Net::HTTP+UploadIO fix multipart)
#   - ffmpeg_available? (nuevo — cache del check)
#   - extension_for_content_type (nuevo — map MIME → ext)
#
# Dependencia runtime: ffmpeg (instalado por Dockerfile.snippet de este mod).
# =============================================================================

module ChatwootMods
  module AudioPttVoice
    def send_attachment_message(phone_number, message)
      attachment = message.attachments.first
      normalize_opus_content_type(attachment)
      type = %w[image audio video].include?(attachment.file_type) ? attachment.file_type : 'document'

      # Audios no-OGG: convertir a OGG/Opus y enviar como PTT.
      # Cubre: app móvil (AAC/M4A), Safari (M4A), Chrome viejo (WebM), cualquier browser
      # Si la conversión falla, cae al envío regular abajo (graceful fallback).
      if type == 'audio' && attachment.file.content_type != 'audio/ogg'
        result = send_converted_voice_message(phone_number, message, attachment)
        return result if result
      end

      type_content = build_attachment_content(type, attachment, message)
      response = HTTParty.post(
        "#{phone_id_path('v24.0')}/messages",
        headers: api_headers,
        body: {
          :messaging_product => 'whatsapp',
          :context => whatsapp_reply_context(message),
          'to' => phone_number,
          'type' => type,
          type.to_s => type_content
        }.to_json
      )

      process_response(response, message)
    end

    private

    # Todos los audios que envían las asesoras son voz (no música ni efectos).
    # Override del default upstream que requería is_voice_message flag.
    def voice_message?(type, _attachment)
      type == 'audio'
    end

    # Marcel gem puede re-detectar archivos OGG/Opus como audio/opus tras attach.
    # WhatsApp Cloud API requiere audio/ogg para voice messages — normalizar.
    def normalize_opus_content_type(attachment)
      return unless attachment.file.attached?

      blob = attachment.file.blob
      return unless blob.content_type == 'audio/opus'

      return if blob.update(content_type: 'audio/ogg')

      Rails.logger.error("[chatwoot-mods/audio-ptt-voice] failed to normalize blob #{blob.id} content_type")
    end

    def build_attachment_content(type, attachment, message)
      type_content = { 'link' => attachment.download_url }
      type_content['caption'] = message.outgoing_content unless %w[audio sticker].include?(type)
      type_content['filename'] = attachment.file.filename if type == 'document'
      type_content['voice'] = true if voice_message?(type, attachment)
      type_content
    end

    def send_converted_voice_message(phone_number, message, attachment)
      return nil unless ffmpeg_available?

      blob = attachment.file.blob
      input_ext = extension_for_content_type(blob.content_type)

      Tempfile.create(['voice_in', input_ext]) do |input_file|
        Tempfile.create(['voice_out', '.ogg']) do |output_file|
          input_file.binmode
          input_file.write(blob.download)
          input_file.flush

          # Convertir a OGG/Opus: mono, codec Opus, 32kbps (calidad voz)
          success = system(
            'ffmpeg', '-y', '-i', input_file.path,
            '-ac', '1', '-c:a', 'libopus', '-b:a', '32k',
            output_file.path,
            [:out, :err] => '/dev/null'
          )

          unless success && File.size(output_file.path) > 0
            Rails.logger.warn "[chatwoot-mods/audio-ptt-voice] ffmpeg conversion failed for attachment #{attachment.id}"
            return nil
          end

          # Subir OGG convertido a Meta Media API
          media_id = upload_media_to_whatsapp(output_file.path)
          return nil if media_id.blank?

          # Enviar como voice message usando media_id
          response = HTTParty.post(
            "#{phone_id_path('v24.0')}/messages",
            headers: api_headers,
            body: {
              messaging_product: 'whatsapp',
              context: whatsapp_reply_context(message),
              to: phone_number,
              type: 'audio',
              audio: { id: media_id, voice: true }
            }.to_json
          )
          process_response(response, message)
        end
      end
    rescue StandardError => e
      Rails.logger.error "[chatwoot-mods/audio-ptt-voice] conversion error for attachment #{attachment.id}: #{e.message}"
      nil
    end

    # NOTA CRÍTICA: HTTParty con `body: { file: File.open(...) }` NO serializa el
    # binary correctamente en multipart — Meta responde "(#100) The parameter file
    # is required". Usar Net::HTTP::Post::Multipart con UploadIO en su lugar
    # (gem multipart-post, ya en el bundle de Chatwoot).
    # Bug confirmado en producción Trawi 2026-05-23, fix validado con 3 evidencias.
    def upload_media_to_whatsapp(file_path)
      require 'net/http/post/multipart'

      uri = URI("#{phone_id_path('v24.0')}/media")
      http = Net::HTTP.new(uri.host, uri.port)
      http.use_ssl = true

      req = Net::HTTP::Post::Multipart.new(
        uri.request_uri,
        'messaging_product' => 'whatsapp',
        'type' => 'audio/ogg',
        'file' => UploadIO.new(File.open(file_path), 'audio/ogg', 'voice.ogg')
      )
      req['Authorization'] = "Bearer #{whatsapp_channel.provider_config['api_key']}"

      response = http.request(req)

      if response.code.to_i == 200
        JSON.parse(response.body)['id']
      else
        Rails.logger.error "[chatwoot-mods/audio-ptt-voice] media upload failed: #{response.body}"
        nil
      end
    rescue StandardError => e
      Rails.logger.error "[chatwoot-mods/audio-ptt-voice] media upload error: #{e.message}"
      nil
    end

    def ffmpeg_available?
      @ffmpeg_available = system('which ffmpeg > /dev/null 2>&1') if @ffmpeg_available.nil?
      @ffmpeg_available
    end

    def extension_for_content_type(content_type)
      case content_type
      when 'audio/webm' then '.webm'
      when 'audio/mp4', 'audio/m4a', 'audio/x-m4a' then '.m4a'
      when 'audio/mpeg', 'audio/mp3' then '.mp3'
      when 'audio/wav' then '.wav'
      else '.audio'
      end
    end
  end
end

Rails.application.config.to_prepare do
  Whatsapp::Providers::WhatsappCloudService.prepend(ChatwootMods::AudioPttVoice)
end

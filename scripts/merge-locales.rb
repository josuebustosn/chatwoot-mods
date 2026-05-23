#!/usr/bin/env ruby
# =============================================================================
# merge-locales.rb
#
# Deep-mergea el locales.json de un mod dentro de los archivos JSON de locales
# que ya existen en Chatwoot.
#
# Uso:
#   ruby merge-locales.rb <mod_locales.json> <chatwoot_locale_dir>
#
# Estructura esperada del locales.json del mod:
#   {
#     "en": {
#       "settings": { "COMPONENTS": { "MI_FEATURE": { "TITLE": "Mi Feature" } } },
#       "conversation": { "ALGO": { "KEY": "Valor" } }
#     },
#     "es": { ... },
#     "pt_BR": { ... }
#   }
#
# Estructura destino (layout de Chatwoot):
#   app/javascript/dashboard/i18n/locale/<lang>/<file>.json
#
# Comportamiento:
#   - Solo mergea en archivos de locale que ya existen (no crea idiomas nuevos)
#   - Deep merge: keys anidadas se preservan a menos que el mod las sobrescriba
#   - Preserva el orden existente de keys; keys nuevas se agregan al final
# =============================================================================

require 'json'

def deep_merge!(target, source)
  source.each do |key, value|
    if target[key].is_a?(Hash) && value.is_a?(Hash)
      deep_merge!(target[key], value)
    else
      target[key] = value
    end
  end
  target
end

mod_locales_file = ARGV[0]
target_dir       = ARGV[1]

unless mod_locales_file && target_dir
  warn "Uso: ruby merge-locales.rb <mod_locales.json> <chatwoot_locale_dir>"
  exit 1
end

unless File.exist?(mod_locales_file)
  warn "ERROR: archivo de locales del mod no encontrado: #{mod_locales_file}"
  exit 1
end

unless Dir.exist?(target_dir)
  warn "ERROR: directorio destino de locales no encontrado: #{target_dir}"
  exit 1
end

mod_data = JSON.parse(File.read(mod_locales_file))

mod_data.each do |lang, files|
  lang_dir = File.join(target_dir, lang)
  unless Dir.exist?(lang_dir)
    warn "    SKIP locale '#{lang}' (carpeta no existe en Chatwoot)"
    next
  end

  files.each do |file_stem, additions|
    target_file = File.join(lang_dir, "#{file_stem}.json")
    unless File.exist?(target_file)
      warn "    SKIP #{lang}/#{file_stem}.json (archivo no existe en Chatwoot)"
      next
    end

    existing = JSON.parse(File.read(target_file))
    deep_merge!(existing, additions)
    File.write(target_file, JSON.pretty_generate(existing, indent: '  ') + "\n")
    puts "        mergeado → #{lang}/#{file_stem}.json"
  end
end

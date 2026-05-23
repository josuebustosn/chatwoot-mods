# chatwoot-mods

> **Mods opt-in y composable para Chatwoot self-hosted.** Extiende Chatwoot Community Edition con features production-tested sin necesidad de hacer fork.

Aplica uno o varios — cada mod es standalone, hace monkey-patch limpio sobre Chatwoot vía el patrón `prepend_mod_with` de Rails (el mismo patrón que Chatwoot usa internamente para extender sus clases CE con features Enterprise), y se entrega como una capa Docker delgada sobre una imagen oficial de Chatwoot.

Este repo es la versión sanitizada y reproducible de los patches que corren en producción en Trawi. Liberado como Open Source para que otros equipos con Chatwoot self-hosted puedan aprovecharlos.

---

## Mods disponibles

| Mod | Qué hace | Capa | Dependencias runtime |
|-----|----------|------|----------------------|
| **[`read-receipts`](mods/read-receipts/)** | Tics azules en el teléfono del cliente cuando la asesora lee la conversación | Backend | Ninguna |
| **[`typing-indicator`](mods/typing-indicator/)** | "escribiendo..." aparece en el teléfono del cliente cuando la asesora escribe o graba audio | Backend + Frontend | Ninguna |
| **[`audio-ptt-voice`](mods/audio-ptt-voice/)** | Todas las notas de voz de las asesoras (Safari/Chrome/móvil) llegan como burbuja PTT nativa en WhatsApp — ya no como documento gris | Backend | `ffmpeg` |
| **[`link-previews`](mods/link-previews/)** | URLs que envían las asesoras muestran preview rico (imagen + título) en WhatsApp | Backend | Ninguna |
| **[`campaign-attribution`](mods/campaign-attribution/)** | Captura los datos de anuncios Click-To-WhatsApp (CTWA) al crear la conversación y los muestra en la burbuja del chat + sidebar | Backend + Frontend | Ninguna |

Todos los mods son mutuamente independientes. Elige los que necesites.

---

## Quickstart (Docker)

### 1. Construye una imagen custom de Chatwoot con los mods que quieras

```bash
./build.sh \
  --chatwoot-version v4.12.0 \
  --mods audio-ptt-voice,link-previews \
  --image-name miempresa/chatwoot-modded:v4.12.0-custom
```

### 2. Usa esa imagen en tu `docker-compose.yml`

```yaml
services:
  chatwoot:
    image: miempresa/chatwoot-modded:v4.12.0-custom
    # ... resto de tu config actual de Chatwoot
  sidekiq:
    image: miempresa/chatwoot-modded:v4.12.0-custom  # OBLIGATORIO usar la misma — ver nota abajo
    # ... resto de tu config actual de Sidekiq
```

### 3. Desplega

```bash
docker compose up -d
```

Listo. Sin fork, sin patching manual, sin tener que rebuildar a mano cada versión de Chatwoot.

> **⚠️ La imagen de Sidekiq debe ser la misma.** Varios mods (`read-receipts`, `typing-indicator`) encolan jobs en la cola `:low`. Si Sidekiq corre una imagen sin los mods, esos jobs fallan silenciosamente. Siempre actualiza ambos servicios.

> **⚠️ Coolify / compose gestionado:** Agrega `pull_policy: never` a ambos servicios si tu imagen es local (no la pusheaste a un registry). Si no, Coolify intentará hacer pull desde Docker Hub y va a fallar.

---

## Cómo funciona

Este repo **no** es un fork de Chatwoot. Es una capa por encima de las imágenes Docker oficiales de Chatwoot.

```
┌────────────────────────────────────────┐
│  chatwoot/chatwoot:v4.12.0 (upstream)  │
└────────────────────────────────────────┘
            ↑
            │ FROM en el Dockerfile
            │
┌────────────────────────────────────────┐
│  Tu imagen custom                      │
│  ─ Initializers Ruby (monkey patches)  │
│  ─ Overlays frontend (archivos .vue)   │
│  ─ Merges aditivos de locales JSON     │
│  ─ Opcional: ffmpeg vía apk            │
└────────────────────────────────────────┘
```

**Los mods de backend** vienen como initializers de Rails en `config/initializers/chatwoot_mods/*.rb`. Reabren las clases de Chatwoot vía `Module#prepend` — el mismo patrón que Chatwoot mismo usa para extender CE con features Enterprise (`prepend_mod_with`). Cuando upstream cambia el cuerpo de un método, nuestro `super` desde el `prepend` sigue funcionando mientras la firma del método se mantenga. Robusto entre upgrades de versiones menores.

**Los mods de frontend** vienen como archivos `.vue` overlay copiados encima del layout de upstream. Los componentes Vue no soportan extensión en runtime como Ruby, así que overlay es el único approach viable. Si upstream cambia significativamente el componente debajo, hacemos re-merge — pero esto pasa raramente con los componentes que tocamos.

**Las adiciones de locales** se mergean de forma aditiva en los JSON existentes al momento de build (no reemplazamos, hacemos deep-merge con las keys nuevas).

---

## Matriz de compatibilidad

Ve [`matrix/compatibility.md`](matrix/compatibility.md) para la matriz completa versión × mod testeada.

Baseline testeada: **Chatwoot CE v4.12.0** (en producción en Trawi desde 2026-03).

---

## Ejemplos

- **[`examples/trawi-full-stack/`](examples/trawi-full-stack/)** — Cómo Trawi corre los 5 mods juntos en producción
- **[`examples/minimal-audio-only/`](examples/minimal-audio-only/)** — La config más mínima viable (sólo `audio-ptt-voice`)

---

## Por qué existe este repo

Chatwoot self-hosted es excelente hasta que te topas con sus rough edges en producción:

- Los clientes WhatsApp no ven tics azules cuando una asesora lee → piensan que los están ignorando
- Las notas de voz desde Safari llegan como adjunto "documento" gris en vez de burbuja de voz → fricción en la confianza del cliente
- Lo que gastas en anuncios CTWA es invisible dentro de Chatwoot → no hay forma de atribuir revenue de vuelta a anuncios específicos

Cada uno de estos gaps tiene un fix bien conocido en la comunidad. Los fixes se redescubren, se aplican a mano, y se pierden en cada upgrade de Chatwoot. Este repo formaliza los fixes para que los apliques una sola vez, declarativamente, y nunca los pierdas.

---

## Contribuir

PRs bienvenidos. Para proponer un mod nuevo, sigue la estructura de uno existente:

```
mods/<nombre-del-mod>/
├── README.md          # Qué hace, preview UX, checklist de testing
├── initializer.rb     # Monkey patches Ruby (backend) — obligatorio
├── lib/               # Opcional: clases Ruby nuevas (ej. Sidekiq jobs)
├── overlay/           # Opcional: archivos overlay Vue/JS (frontend)
├── locales.json       # Opcional: adiciones de i18n
├── Dockerfile.snippet # Opcional: instrucciones RUN extras (ej. deps apt)
└── compat.yml         # Versiones de Chatwoot testeadas
```

Cada mod debe ser **mutuamente independiente** — sin imports entre mods. Si dos mods tocan el mismo método de Chatwoot, deben componer limpio (módulos separados, prepends separados).

---

## Licencia

MIT — ver [LICENSE](LICENSE).

---

## Créditos

Construido y battle-tested en [Trawi](https://trawi.net) (agencia de viajes, ~250 conversaciones WhatsApp diarias). Liberado como OSS para que otros equipos de ops Chatwoot no tengan que reinventar estos patches.

El bug fix que motivó esta liberación OSS: bug de serialización multipart de HTTParty en el endpoint de upload de media a Meta (fallback silencioso a link MP3 en vez de OGG opus PTT nativo). Write-up detallado: [`mods/audio-ptt-voice/README.md`](mods/audio-ptt-voice/README.md).

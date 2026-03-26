# AGENTS.md

## Proyecto

WhatsApp Barber Assistant construido con n8n + Supabase + Google Sheets, siguiendo `PRD.md`.

## Fuente de verdad

1. `PRD.md`
2. `AGENTS.md`
3. skills instaladas

Si hay conflicto, respetar ese orden.

## Skills instaladas y uso esperado

El agente debe apoyarse activamente en estas skills durante la implementación:

- `n8n-workflow-patterns`
  - usar para estructurar workflows modulares, separando responsabilidades
- `n8n-validation-expert`
  - usar para validar que cada workflow JSON sea consistente e importable
- `n8n-node-configuration`
  - usar para configurar correctamente nodos de n8n
- `n8n-expression-syntax`
  - usar para expresiones de n8n y referencias entre nodos
- `n8n-code-javascript`
  - usar para toda lógica en nodos Code
- `supabase-postgres-best-practices`
  - usar para schema SQL, índices, constraints y escritura segura sobre Supabase

No reinventar patrones que ya cubran estas skills.

## Objetivo del agente

Transformar `PRD.md` en artefactos listos para revisión humana:

- `n8n/workflows/*.json`
- `supabase/schema.sql`
- `supabase/seed_example.sql`
- `docs/*.md`
- `prompts/*.md`
- `sheets/template_config.md`

No operar sistemas en vivo.  
No usar la API de n8n.  
Todo workflow debe generarse como JSON importable.

## Reglas mínimas no negociables

- no usar la API de n8n
- no hardcodear credenciales
- no hardcodear datos del negocio
- no usar IA para calcular disponibilidad
- no confirmar turnos sin revalidar slot
- no reprocesar mensajes inbound duplicados
- no ignorar sesiones conversacionales activas
- no salir del alcance definido en `PRD.md`

## Arquitectura obligatoria

Mantener arquitectura modular. No crear un workflow monolítico.

Workflows esperados:

- `WF-01-wa_inbound_router`
- `WF-02-wa_audio_transcription`
- `WF-03-load_business_config`
- `WF-04-detect_intent_and_entities`
- `WF-05-answer_faq`
- `WF-06-booking_get_availability`
- `WF-07-booking_confirm_appointment`
- `WF-08-cancel_appointment`
- `WF-09-reschedule_appointment`
- `WF-10-send_whatsapp_message`
- `WF-11-daily_reminders`
- `WF-12-pre_reminders`

## Reglas del dominio

- la configuración del negocio se lee desde Google Sheets
- la agenda vive en Supabase
- el sistema debe soportar 1 o varios barberos
- las fechas del usuario se interpretan en la timezone del negocio
- los timestamps persistidos deben guardarse en UTC
- si hay sesión activa y el mensaje encaja con el estado actual, `state` tiene prioridad sobre `intent`
- la disponibilidad se calcula con lógica determinística usando horarios, overrides, breaks y turnos existentes
- deduplicar inbound por `provider_message_id`

## Orden de construcción

1. `supabase/schema.sql`
2. `supabase/seed_example.sql`
3. `sheets/template_config.md`
4. `docs/data-model.md`
5. `prompts/classify-intent.md`
6. `WF-03-load_business_config.json`
7. `WF-10-send_whatsapp_message.json`
8. `WF-02-wa_audio_transcription.json`
9. `WF-04-detect_intent_and_entities.json`
10. `WF-01-wa_inbound_router.json`
11. `WF-05-answer_faq.json`
12. `WF-06-booking_get_availability.json`
13. `WF-07-booking_confirm_appointment.json`
14. `WF-08-cancel_appointment.json`
15. `WF-09-reschedule_appointment.json`
16. `WF-11-daily_reminders.json`
17. `WF-12-pre_reminders.json`

## Reglas para los workflows n8n

- usar nombres exactos de workflows definidos arriba
- usar `n8n-nodes-base.code` para lógica JS
- mantener JSON válido y consistente
- conexiones claras entre nodos
- layout entendible
- usar `Execute Workflow` para subworkflows
- validar cada workflow antes de darlo por terminado

## Reglas para código y datos

- JS claro y corto dentro de Code nodes
- SQL compatible con Supabase/Postgres
- mantener consistencia entre schema, docs y workflows
- si cambia el contrato de datos, actualizar todos los archivos afectados

## Definición de terminado

Un archivo está terminado solo si:

- respeta `PRD.md`
- respeta este `AGENTS.md`
- aprovecha las skills instaladas
- tiene sintaxis válida
- no contiene hardcodes indebidos
- está listo para revisión humana

Esta versión hace 4 cosas mejor que la anterior:

menciona explícitamente las skills y qué rol cumple cada una
recorta contexto duplicado que ya vive en el PRD
deja reglas duras del proyecto, sin volver a documentar todo
obliga al agente a apoyarse en las skills en vez de improvisar

También te recomiendo una micro mejora extra: arriba de todo, agregar una línea muy directa como esta:

Antes de implementar cualquier archivo, revisar las skills instaladas relevantes para esa tarea y aplicar sus patrones.

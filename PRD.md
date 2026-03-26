# PRD — Agente WhatsApp para Barberías

**Versión:** 1.0.0  
**Fecha:** 2026-03-26  
**Estado:** Listo para construcción (MVP)

---

## 1. Visión del producto

Sistema de automatización conversacional por WhatsApp que actúa como asistente de atención y agenda para barberías. El agente responde consultas, toma turnos, gestiona disponibilidad por barbero, y envía recordatorios automáticos, todo sin intervención manual del dueño.

La barbería puede configurar precios, servicios, horarios, barberos y días cerrados desde un Google Sheet, sin depender del desarrollador.

---

## 2. Objetivos

### Negocio

- Reducir tiempo del dueño respondiendo WhatsApp manualmente
- Eliminar turnos perdidos mediante recordatorios automáticos
- Escalar a múltiples barberías usando el mismo stack (multi-tenant)
- Entregar un producto vendible sin customización por cliente

### Técnicos

- Modular: cada workflow tiene una única responsabilidad
- Sin API paga de n8n — workflows generados como JSON importables
- Config 100% editable desde Google Sheets por el cliente final
- Soporte nativo para texto y audios
- Soporte para 1 o múltiples barberos desde el inicio

---

## 3. Stack tecnológico

| Capa                      | Tecnología                                               |
| ------------------------- | -------------------------------------------------------- |
| Canal de mensajería       | WhatsApp Cloud API (Meta)                                |
| Motor de automatización   | n8n (self-hosted)                                        |
| Configuración del negocio | Google Sheets                                            |
| Persistencia operativa    | Supabase (PostgreSQL)                                    |
| LLM / clasificación       | OpenAI GPT-4o-mini                                       |
| Transcripción de audio    | OpenAI Whisper                                           |
| Zona horaria              | Configurable por negocio (ej: America/Argentina/Cordoba) |

---

### Política de timezone y timestamps

- Todos los timestamps persistidos en Supabase deben guardarse en UTC (`TIMESTAMPTZ`).
- Toda interpretación de fechas relativas del usuario ("hoy", "mañana", "el jueves") debe resolverse usando la timezone del negocio (`business.timezone` o `config_general.timezone`).
- Todos los mensajes al usuario deben mostrarse en hora local del negocio.
- Los workflows de recordatorio deben calcular los rangos usando la timezone del negocio, aunque n8n o la base operen internamente en UTC.
- Nunca asumir la timezone del servidor.

## 4. Actores del sistema

| Actor         | Descripción                                        |
| ------------- | -------------------------------------------------- |
| Cliente final | Persona que escribe por WhatsApp                   |
| Barbería      | Dueño/encargado que configura el Sheet             |
| Barbero       | Profesional con agenda individual                  |
| Sistema       | El agente n8n que procesa y responde               |
| Desarrollador | Solo interviene en setup inicial y actualizaciones |

---

## 5. Casos de uso — MVP

### 5.1 Consultas generales (FAQ)

- Precios de servicios
- Dirección y link de Google Maps
- Horarios de atención
- Medios de pago
- Servicios disponibles
- Políticas de cancelación

### 5.2 Agenda de turnos

- Solicitar turno para un servicio
- Ver disponibilidad real por día y barbero
- Elegir horario de opciones ofrecidas
- Confirmar reserva
- Recibir confirmación con detalles

### 5.3 Recordatorios automáticos

- Recordatorio el día del turno (08:00 hs)
- Recordatorio pre-turno 2 horas antes (opcional, MVP-2)

### 5.4 Gestión de turnos

- Cancelar próximo turno confirmado
- Reprogramar a nueva fecha/hora

### 5.5 Soporte de audios

- Transcribir mensaje de voz
- Procesar igual que texto
- Fallback si el audio no es comprensible

---

## 6. Casos de uso — fuera de MVP (v2)

- Pagos o señas
- Campañas automáticas (reactivación de clientes)
- Panel admin con métricas
- Múltiples sucursales por negocio
- Notificaciones al barbero cuando entra un turno
- Integración con Google Calendar

---

## 7. Arquitectura de workflows en n8n

### Mapa general

```
WhatsApp Entrada
       ↓
WF-01 wa_inbound_router
       ├──→ WF-02 wa_audio_transcription (si es audio)
       ├──→ WF-03 load_business_config
       ├──→ WF-04 detect_intent_and_entities
       │
       ├──→ WF-05 answer_faq
       ├──→ WF-06 booking_get_availability
       │         ↓
       │    WF-07 booking_confirm_appointment
       ├──→ WF-08 cancel_appointment
       └──→ WF-09 reschedule_appointment
                ↓
         WF-10 send_whatsapp_message (subworkflow)

Cron jobs independientes:
WF-11 daily_reminders (08:00 todos los días)
WF-12 pre_reminders   (cada 30 min, 2hs antes)
```

---

### WF-01 | wa_inbound_router

**Responsabilidad:** Punto de entrada. Normaliza, identifica tipo de mensaje, carga config, detecta intención, deriva.

**Trigger:** Webhook (POST desde WhatsApp Cloud API)

**Nodos:**

1. `Webhook` — recibe payload
2. `Code: normalize_payload` — transforma a formato interno estándar
3. `Execute Workflow: load_business_config` — carga config desde Sheet
4. `IF: is_audio` — branch si message_type == "audio"
5. `Execute Workflow: wa_audio_transcription` — solo si es audio
6. `Code: merge_text` — define `incoming_text_normalized`
7. `Supabase: check_message_deduplication` — verifica si `provider_message_id` ya fue procesado
8. `IF: duplicated_message` — si ya existe, terminar sin reprocesar
9. `Supabase: upsert_customer` — crea/actualiza cliente
10. `Supabase: get_active_session` — carga estado conversacional activo
11. `Execute Workflow: detect_intent_and_entities`
12. `Supabase: insert_message_log` — guarda el ingreso
13. `Switch: route_by_intent_or_state` — deriva a subworkflow

### Regla de idempotencia inbound

Si llega un mensaje con `provider_message_id` ya registrado como `inbound`, el workflow no debe volver a procesarlo ni responder nuevamente. Debe terminar silenciosamente o devolver una respuesta técnica vacía según la necesidad del webhook.

### Regla de prioridad: estado conversacional vs nueva intención

Si existe una `conversation_session` activa y no expirada, el sistema debe priorizar el `state` actual por encima de una nueva intención detectada, siempre que el mensaje sea compatible con ese estado.

Ejemplos:

- Si `state = awaiting_slot_selection` y el cliente responde "1", "la segunda" o "el de las 16", debe interpretarse como selección de slot.
- Si `state = awaiting_date_selection` y el cliente responde "mañana" o "el viernes", debe interpretarse como fecha, no como nueva intención separada.

Excepciones: una nueva intención explícita puede interrumpir el flujo actual si el mensaje expresa con claridad:

- cancelación (`cancel_appointment`)
- reprogramación (`reschedule_appointment`)
- consulta FAQ fuerte (`ask_prices`, `ask_location`, `ask_hours`)
- reinicio conversacional ("empezar de nuevo", "quiero sacar otro turno")

Si la sesión está expirada, tratar el mensaje como una conversación nueva.

**Formato de salida interna estándar:**

```json
{
  "business_phone": "+549351...",
  "customer_phone": "+549351...",
  "message_type": "text",
  "incoming_text_normalized": "hola quiero turno mañana",
  "provider_message_id": "wamid.xxx",
  "timestamp": "2026-03-26T10:00:00Z",
  "business_config": {},
  "session": {},
  "intent": "book_appointment",
  "entities": {}
}
```

---

### WF-02 | wa_audio_transcription

**Responsabilidad:** Descargar y transcribir audio de WhatsApp.

**Nodos:**

1. `HTTP Request: get_media_url` — obtiene URL descargable desde Meta API
2. `HTTP Request: download_audio` — descarga binario
3. `OpenAI: whisper_transcription` — transcribe
4. `Code: cleanup_transcript` — normaliza texto

**Salida:**

```json
{
  "transcript": "quería saber si hay turno mañana a las 5",
  "confidence_note": "ok"
}
```

**Reglas:**

- Si transcript está vacío → responder con fallback de audio no entendido
- Audios mayores a 60 segundos → rechazar con mensaje amable
- Guardar transcript siempre en message_log

---

### WF-03 | load_business_config

**Responsabilidad:** Leer todo el Google Sheet y devolver objeto de configuración.

**Nodos:**

1. `Supabase: get_business_by_phone`
2. `Google Sheets: read config_general`
3. `Google Sheets: read services`
4. `Google Sheets: read barbers`
5. `Google Sheets: read weekly_schedule`
6. `Google Sheets: read date_overrides`
7. `Google Sheets: read faq`
8. `Code: transform_to_config_object`

**Salida:**

```json
{
  "business": { "id": "biz_1", "name": "Barbería Norte", "timezone": "America/Argentina/Cordoba" },
  "general": {
    "address": "Av. Siempre Viva 123",
    "google_maps_link": "https://...",
    "min_hours_before_booking": 2,
    "max_booking_days_ahead": 30,
    "booking_slot_step_min": 15,
    "cancellation_limit_hours": 3
  },
  "services": [
    { "service_id": "1", "name": "Corte clásico", "duration_min": 45, "price": 9000, "active": true }
  ],
  "barbers": [
    { "barber_id": "1", "name": "Juan", "active": true, "priority": 1, "services_csv": "1,2,3" }
  ],
  "weekly_schedule": [...],
  "date_overrides": [...],
  "faq": [...]
}
```

---

### WF-04 | detect_intent_and_entities

**Responsabilidad:** Clasificar intención y extraer entidades del mensaje.

**Estrategia:** Primero reglas simples (keywords), luego IA si no hay match claro.

**Nodos:**

1. `Code: rule_based_preclassifier` — match por palabras clave
2. `IF: confident_match` — si tiene alta confianza, salta a salida
3. `OpenAI: structured_extraction` — prompt para JSON con intención + entidades
4. `Code: map_entities_to_catalog` — convierte nombres a IDs, resuelve fechas relativas

**Intenciones posibles:**

```
ask_prices | ask_location | ask_hours | ask_services | ask_payment
book_appointment | cancel_appointment | reschedule_appointment
confirm_selection | fallback
```

**Salida:**

```json
{
  "intent": "book_appointment",
  "confidence": 0.91,
  "entities": {
    "service_id": "2",
    "service_name": "Corte + barba",
    "requested_date": "2026-03-27",
    "requested_period": "afternoon",
    "barber_id": null
  }
}
```

**Prompt base para OpenAI:**

```
Eres un clasificador de intenciones para un asistente de barbería.
Analiza el mensaje y devuelve SOLO un JSON con este formato exacto:
{
  "intent": "book_appointment|ask_prices|ask_location|ask_hours|cancel_appointment|reschedule_appointment|confirm_selection|fallback",
  "entities": {
    "service_name": null,
    "barber_name": null,
    "requested_date_text": null,
    "requested_period": null
  }
}
No respondas nada más. Solo el JSON.
Mensaje: {{message}}
```

---

### WF-05 | answer_faq

**Responsabilidad:** Responder consultas comunes sin lógica de agenda.

**Nodos:**

1. `Switch: faq_intent` — branch por tipo de consulta
2. `Code: build_response` — construye mensaje desde config
3. `Execute Workflow: send_whatsapp_message`
4. `Supabase: reset_session`

**Ejemplo respuesta precios:**

```
Estos son nuestros servicios:
• Corte clásico: $9.000
• Corte + barba: $13.000
• Barba: $6.000

¿Querés que te muestre qué horarios tenemos disponibles?
```

---

### WF-06 | booking_get_availability

**Responsabilidad:** Gestionar el flujo de reserva hasta mostrar opciones disponibles.

**Nodos:**

1. `Code: merge_context` — combina sesión anterior + entidades nuevas
2. `IF: missing_service` → pedir servicio, guardar estado `awaiting_service_selection`
3. `IF: missing_date` → pedir fecha, guardar estado `awaiting_date_selection`
4. `Code: resolve_candidate_barbers` — filtra por servicio y activos
5. `IF: no_barbers_available` → responder sin cobertura
6. `Code: build_day_windows` — arma jornada por barbero según `weekly_schedule` y `date_overrides`
7. `Supabase: get_existing_appointments` — turnos confirmados del día
8. `Code: calculate_available_slots` — lógica central de disponibilidad
9. `IF: no_slots_found` → ofrecer día siguiente
10. `Code: build_slot_message`
11. `Supabase: update_session` — estado `awaiting_slot_selection`
12. `Execute Workflow: send_whatsapp_message`

**Algoritmo de cálculo de slots (nodo calculate_available_slots):**

```
PARA cada barbero candidato:
  1. Verificar que el día no esté bloqueado (date_overrides ALL o barbero específico)
  2. Obtener jornada laboral del día (weekly_schedule)
  3. Restar breaks (break_start / break_end)
  4. Restar bloqueos especiales del día
  5. Restar turnos ya tomados (start_time a end_time)
  6. Generar slots cada `booking_slot_step_min` minutos
  7. Filtrar slots donde: slot_start + duration_min <= slot_end (ventana libre)
  8. Filtrar por min_hours_before_booking (anticipación mínima)
  9. Filtrar por requested_period si vino (mañana / tarde / noche)
  10. Ordenar por hora y prioridad del barbero
FIN

Devolver máximo 4-5 slots combinados entre barberos.
```

**Ejemplo mensaje de slots:**

```
Para mañana tengo estos horarios disponibles (Corte + barba):

1) 16:00 con Juan
2) 16:30 con Pedro
3) 17:15 con Juan

Respondeme con el número que prefieras.
```

---

### WF-07 | booking_confirm_appointment

**Responsabilidad:** Recibir elección del usuario, revalidar y crear el turno.

**Nodos:**

1. `Supabase: get_active_session`
2. `Code: parse_slot_selection` — mapea "1", "2", "el de las 16", "con Juan" a un slot
3. `IF: invalid_selection` → pedir aclaración
4. `IF: missing_customer_name` → opcional, pedir nombre
5. `Supabase: recheck_slot_availability` — **CRÍTICO: revalidar antes de confirmar**
6. `IF: slot_taken` → informar y recalcular
7. `Supabase: insert_appointment`
8. `Supabase: clear_session`
9. `Code: build_confirmation_message`
10. `Execute Workflow: send_whatsapp_message`

**Ejemplo confirmación:**

```
✅ Listo, quedó confirmado tu turno:

📅 Jueves 26/03 a las 16:00
✂️ Corte + barba con Juan
📍 Av. Siempre Viva 123
🗺️ https://maps.google.com/...

Si necesitás cambiarlo, escribime por acá.
```

---

### WF-08 | cancel_appointment

**Responsabilidad:** Cancelar próximo turno del cliente.

**Nodos:**

1. `Supabase: find_next_confirmed_appointment_by_phone`
2. `IF: not_found` → "No encontré ningún turno próximo"
3. `Code: check_cancellation_window` — valida si faltan al menos `cancellation_limit_hours`
4. `IF: outside_cancellation_window` → informar que ya no puede cancelarse automáticamente
5. `IF: awaiting_confirmation` → mostrar detalle, pedir confirmación
6. `Code: parse_yes_no`
7. `Supabase: update_status_to_cancelled`
8. `Supabase: reset_session`
9. `Execute Workflow: send_whatsapp_message`

---

### Regla de cancelación automática

Si faltan menos horas que `cancellation_limit_hours` para el turno, el sistema no debe cancelar automáticamente. Debe responder con un mensaje amable indicando que ya está fuera de la ventana automática de cancelación y, si aplica, derivar a contacto humano.

### WF-09 | reschedule_appointment

**Responsabilidad:** Cambiar fecha/hora de un turno existente.

**Nodos:**

1. `Supabase: find_next_confirmed_appointment`
2. `IF: not_found` → informar
3. `IF: missing_new_date` → pedir nueva fecha
4. `Code: build_rebooking_request` — reutiliza servicio y barbero del turno original
5. `Execute Workflow: booking_get_availability` — en modo reprogramación
6. (cuando el usuario elige nuevo slot) → `Supabase: update_appointment` a `rescheduled`
7. `Supabase: insert_new_appointment` — nuevo turno en `confirmed`
8. `Execute Workflow: send_whatsapp_message`

---

### WF-10 | send_whatsapp_message

**Responsabilidad:** Subworkflow centralizado para enviar mensajes salientes.

**Input:**

```json
{
  "to": "+549351...",
  "message_text": "Hola, tu turno es...",
  "business_config": {}
}
```

**Nodos:**

1. `HTTP Request: whatsapp_send_text` — POST a Meta Cloud API
2. `Supabase: insert_outbound_log`

Todos los workflows envían por este subworkflow. Nunca directamente.

---

### WF-11 | daily_reminders

**Responsabilidad:** Recordatorio del día a las 08:00.

**Trigger:** Cron `0 8 * * *` (hora local del negocio)

**Nodos:**

1. `Supabase: get_confirmed_appointments_today` — `reminder_sent_day = false`
2. `Loop Over Items`
3. `Code: build_reminder_message`
4. `Execute Workflow: send_whatsapp_message`
5. `Supabase: mark_reminder_sent_day_true`

**Ejemplo mensaje:**

```
Hola Nicolás 👋 Te recordamos tu turno de hoy:

🕡 18:30 con Pedro
✂️ Corte clásico
📍 Barbería Norte — Av. X 123

Si necesitás reprogramar, respondé este mensaje.
```

---

### WF-12 | pre_reminders

**Responsabilidad:** Recordatorio 2 horas antes del turno.

**Trigger:** Cron cada 30 min

**Nodos:**

1. Buscar turnos entre `now + 2h` y `now + 2.5h`
2. Filtrar `reminder_sent_before = false`
3. Enviar y marcar

---

## 8. Google Sheets — Estructura exacta

### Hoja: `config_general`

| key                       | value                           |
| ------------------------- | ------------------------------- |
| business_name             | Barbería Norte                  |
| address                   | Av. Siempre Viva 123            |
| google_maps_link          | https://...                     |
| timezone                  | America/Argentina/Cordoba       |
| currency_symbol           | $                               |
| booking_slot_step_min     | 15                              |
| max_booking_days_ahead    | 30                              |
| min_hours_before_booking  | 2                               |
| cancellation_limit_hours  | 3                               |
| welcome_message           | Hola, soy el asistente de...    |
| reminder_message_template | Hola {nombre}, te recordamos... |
| payments_info             | Efectivo y transferencia        |
| audio_enabled             | true                            |
| openai_enabled            | true                            |

---

### Hoja: `services`

| service_id | name          | duration_min | price | active | description |
| ---------- | ------------- | ------------ | ----- | ------ | ----------- |
| 1          | Corte clásico | 45           | 9000  | true   |             |
| 2          | Corte + barba | 60           | 13000 | true   |             |
| 3          | Barba         | 30           | 6000  | true   |             |

---

### Hoja: `barbers`

| barber_id | name  | active | priority | services_csv |
| --------- | ----- | ------ | -------- | ------------ |
| 1         | Juan  | true   | 1        | 1,2,3        |
| 2         | Pedro | true   | 2        | 1,3          |

---

### Hoja: `weekly_schedule`

| barber_id | weekday  | active | start_time | end_time | break_start | break_end |
| --------- | -------- | ------ | ---------- | -------- | ----------- | --------- |
| 1         | monday   | true   | 09:00      | 19:00    | 13:00       | 14:00     |
| 1         | tuesday  | true   | 09:00      | 19:00    | 13:00       | 14:00     |
| 1         | saturday | true   | 09:00      | 14:00    |             |           |
| 1         | sunday   | false  |            |          |             |           |
| 2         | monday   | true   | 10:00      | 20:00    | 13:30       | 14:30     |

Días de semana: `monday tuesday wednesday thursday friday saturday sunday`

---

### Hoja: `date_overrides`

| date       | barber_id | closed_all_day | start_block | end_block | reason               |
| ---------- | --------- | -------------- | ----------- | --------- | -------------------- |
| 2026-04-02 | ALL       | true           |             |           | Feriado Semana Santa |
| 2026-04-10 | 2         | false          | 14:00       | 18:00     | Médico               |
| 2026-04-20 | ALL       | true           |             |           | Vacaciones           |

`barber_id = ALL` aplica cierre total del local.

---

### Hoja: `faq`

| intent       | title          | response                | active |
| ------------ | -------------- | ----------------------- | ------ |
| ask_prices   | Precios        | {prices_list}           | true   |
| ask_location | Dirección      | {address} - {maps_link} | true   |
| ask_hours    | Horarios       | {schedule_text}         | true   |
| ask_payment  | Medios de pago | {payments_info}         | true   |

---

## 9. Base de datos Supabase — Schema SQL

```sql
-- Negocios (multi-tenant desde el inicio)
CREATE TABLE businesses (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  name TEXT NOT NULL,
  whatsapp_phone TEXT UNIQUE NOT NULL,
  timezone TEXT DEFAULT 'America/Argentina/Cordoba',
  sheet_id TEXT,
  active BOOLEAN DEFAULT true,
  created_at TIMESTAMPTZ DEFAULT NOW()
);

-- Clientes
CREATE TABLE customers (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id UUID REFERENCES businesses(id),
  phone TEXT NOT NULL,
  name TEXT,
  notes TEXT,
  last_seen_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(business_id, phone)
);

-- Turnos
CREATE TABLE appointments (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id UUID REFERENCES businesses(id),
  customer_id UUID REFERENCES customers(id),
  barber_id TEXT NOT NULL,
  barber_name_snapshot TEXT,
  service_id TEXT NOT NULL,
  service_name_snapshot TEXT,
  appointment_date DATE NOT NULL,
  start_time TIME NOT NULL,
  end_time TIME NOT NULL,
  status TEXT DEFAULT 'confirmed'
    CHECK (status IN ('confirmed','cancelled','rescheduled','completed','no_show')),
  source TEXT DEFAULT 'whatsapp',
  notes TEXT,
  reminder_sent_day BOOLEAN DEFAULT false,
  reminder_sent_before BOOLEAN DEFAULT false,
  created_at TIMESTAMPTZ DEFAULT NOW(),
  updated_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE UNIQUE INDEX uniq_active_barber_slot
ON appointments (business_id, barber_id, appointment_date, start_time)
WHERE status IN ('confirmed', 'no_show', 'completed');
### Regla de unicidad operativa del slot

No pueden existir dos turnos activos para el mismo `business_id`, `barber_id`, `appointment_date` y `start_time`.

La lógica de aplicación debe revalidar disponibilidad antes de confirmar, y la base de datos debe reforzar esa regla con un índice único parcial para evitar colisiones por concurrencia.

-- Sesiones conversacionales
CREATE TABLE conversation_sessions (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id UUID REFERENCES businesses(id),
  phone TEXT NOT NULL,
  state TEXT DEFAULT 'idle',
  context_json JSONB DEFAULT '{}',
  expires_at TIMESTAMPTZ DEFAULT (NOW() + INTERVAL '30 minutes'),
  updated_at TIMESTAMPTZ DEFAULT NOW(),
  created_at TIMESTAMPTZ DEFAULT NOW(),
  UNIQUE(business_id, phone)
);

-- Log de mensajes
CREATE TABLE message_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  business_id UUID REFERENCES businesses(id),
  phone TEXT NOT NULL,
  direction TEXT CHECK (direction IN ('inbound', 'outbound')),
  message_type TEXT,
  raw_text TEXT,
  normalized_text TEXT,
  transcript TEXT,
  intent TEXT,
  provider_message_id TEXT,
  payload_json JSONB,
  created_at TIMESTAMPTZ DEFAULT NOW()
);
CREATE UNIQUE INDEX uniq_inbound_provider_message
ON message_logs (business_id, provider_message_id, direction)
WHERE provider_message_id IS NOT NULL AND direction = 'inbound';

-- Índices recomendados
CREATE INDEX idx_appointments_date_status ON appointments(appointment_date, status);
CREATE INDEX idx_appointments_business_date ON appointments(business_id, appointment_date);
CREATE INDEX idx_sessions_phone ON conversation_sessions(business_id, phone);
CREATE INDEX idx_logs_phone ON message_logs(business_id, phone);
```

---

## 10. Estados conversacionales

| Estado                          | Descripción                             |
| ------------------------------- | --------------------------------------- |
| `idle`                          | Sin conversación activa                 |
| `awaiting_service_selection`    | Esperando que elija servicio            |
| `awaiting_date_selection`       | Esperando que diga qué día              |
| `awaiting_barber_selection`     | Esperando elección de barbero           |
| `awaiting_slot_selection`       | Esperando que elija horario de la lista |
| `awaiting_booking_confirmation` | Confirmación final de reserva           |
| `awaiting_cancel_confirmation`  | Confirmar si quiere cancelar            |
| `awaiting_reschedule_date`      | Esperando nueva fecha para reprogramar  |
| `awaiting_reschedule_slot`      | Esperando nuevo horario                 |
| `awaiting_name_confirmation`    | Esperando nombre del cliente            |

**Expiración de sesión:** 30 minutos de inactividad → vuelve a `idle`.

**Contexto de sesión (context_json):**

```json
{
  "intent": "book_appointment",
  "service_id": "2",
  "service_name": "Corte + barba",
  "requested_date": "2026-03-27",
  "requested_period": "afternoon",
  "selected_barber_id": null,
  "offered_slots": [
    {
      "slot_id": "tmp1",
      "barber_id": "1",
      "barber_name": "Juan",
      "date": "2026-03-27",
      "start": "16:00",
      "end": "17:00"
    },
    {
      "slot_id": "tmp2",
      "barber_id": "2",
      "barber_name": "Pedro",
      "date": "2026-03-27",
      "start": "16:30",
      "end": "17:30"
    }
  ]
}
```

---

## 11. Reglas de negocio críticas

| Regla                      | Valor por defecto       | Configurable |
| -------------------------- | ----------------------- | ------------ |
| Prioridad de sesión activa | state > intent          | ❌ Fijo      |
| Deduplicación inbound      | por provider_message_id | ❌ Fijo      |
| Anticipación mínima        | 2 horas                 | ✅ Sheet     |
| Máximo días adelante       | 30 días                 | ✅ Sheet     |
| Paso de slots              | 15 minutos              | ✅ Sheet     |
| Límite cancelación         | 3 horas antes           | ✅ Sheet     |
| Expiración sesión          | 30 minutos              | ❌ Fijo      |
| Máx. slots mostrados       | 4-5 por búsqueda        | ❌ Fijo      |

---

## 12. Mensajes del bot — guía de tono

- Frases cortas y directas
- Sin bloques de texto largos
- Emojis funcionales (no decorativos)
- Siempre ofrecer siguiente paso
- Nunca decir "ERROR" al usuario — redireccionar suavemente

**Fallback genérico:**

```
Mmm, no llegué a entenderte bien. ¿Me podés decir si querés saber sobre precios, horarios o sacar un turno?
```

**Fallback audio:**

```
Escuché tu mensaje de voz pero no pude entenderlo bien. ¿Me lo podés escribir o mandar de nuevo?
```

---

## 13. Seguridad y robustez

- Validar firma del webhook de Meta (X-Hub-Signature-256)
- No confiar en IDs o datos del usuario para operaciones directas de DB
- Revalidar disponibilidad del slot justo antes de confirmar (race condition)
- TTL de sesión para conversaciones abandonadas
- Loguear todo (mensajes, intenciones, errores)
- Credenciales solo en Credentials Manager de n8n, nunca hardcodeadas en nodos
- Excluir credentials del repo Git (usar stubs)

---

## 14. Multi-tenant

Todo lleva `business_id`. El sistema funciona para múltiples barberías desde el inicio:

- Cada negocio tiene su número de WhatsApp
- Cada negocio tiene su Google Sheet ID
- Cada negocio tiene su set de barberos, servicios y reglas
- Los workflows son los mismos — solo cambia la configuración

---

## 15. Estructura del repositorio

```
barber-whatsapp-agent/
├── PRD.md
├── AGENTS.md
├── README.md
├── docs/
│   ├── architecture.md
│   ├── data-model.md
│   ├── conversation-flows.md
│   └── setup-guide.md
├── prompts/
│   ├── classify-intent.md
│   └── extract-booking-entities.md
├── n8n/
│   ├── workflows/
│   │   ├── WF-01-wa_inbound_router.json
│   │   ├── WF-02-wa_audio_transcription.json
│   │   ├── WF-03-load_business_config.json
│   │   ├── WF-04-detect_intent_and_entities.json
│   │   ├── WF-05-answer_faq.json
│   │   ├── WF-06-booking_get_availability.json
│   │   ├── WF-07-booking_confirm_appointment.json
│   │   ├── WF-08-cancel_appointment.json
│   │   ├── WF-09-reschedule_appointment.json
│   │   ├── WF-10-send_whatsapp_message.json
│   │   ├── WF-11-daily_reminders.json
│   │   └── WF-12-pre_reminders.json
│   └── credentials/
│       └── README.md  ← solo instrucciones, nunca secrets
├── supabase/
│   ├── schema.sql
│   └── seed_example.sql
└── sheets/
    └── template_config.md  ← instrucciones de la planilla para el cliente
```

---

## 16. Orden de construcción recomendado

### Fase 1 — Base

1. Schema SQL en Supabase
2. Google Sheet template con datos de prueba
3. WF-03 `load_business_config`
4. WF-10 `send_whatsapp_message`

### Fase 2 — Entrada

5. WF-01 `wa_inbound_router`
6. WF-02 `wa_audio_transcription`
7. WF-04 `detect_intent_and_entities`

### Fase 3 — Respuestas

8. WF-05 `answer_faq`
9. WF-06 `booking_get_availability`
10. WF-07 `booking_confirm_appointment`

### Fase 4 — Gestión

11. WF-08 `cancel_appointment`
12. WF-09 `reschedule_appointment`

### Fase 5 — Recordatorios

13. WF-11 `daily_reminders`
14. WF-12 `pre_reminders`

---

## 17. Criterios de aceptación del MVP

- [ ] El bot responde precios, dirección y horarios correctamente
- [ ] El bot puede tomar un turno completo en menos de 4 mensajes
- [ ] La disponibilidad refleja turnos ya tomados sin duplicados
- [ ] Los bloqueos del Sheet se respetan en tiempo real
- [ ] Los recordatorios se envían a las 08:00 del día del turno
- [ ] Un audio de voz se transcribe y procesa igual que texto
- [ ] Cancelar un turno funciona con confirmación previa
- [ ] La barbería puede cambiar precios editando el Sheet sin tocar n8n
- [ ] Un mismo `provider_message_id` inbound no se procesa dos veces
- [ ] No se pueden crear dos turnos confirmados para el mismo barbero, fecha y hora
- [ ] Si existe una sesión activa, respuestas cortas como "1", "sí", "mañana" se interpretan según el estado actual

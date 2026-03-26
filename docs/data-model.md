# Data Model (MVP)

## Principios

- Multi-tenant por `business_id`.
- Timestamps en UTC con `TIMESTAMPTZ`.
- Deduplicacion inbound por `provider_message_id`.
- Integridad de slot activo por indice unico parcial.

## Entidades principales

### `businesses`

- Define cada barberia y su configuracion general de integracion.
- Campos clave: `id`, `whatsapp_phone`, `timezone`, `sheet_id`, `active`.

### `customers`

- Cliente identificado por telefono dentro de un negocio.
- Restriccion clave: `unique (business_id, phone)`.

### `appointments`

- Turnos de la agenda.
- Campos clave:
  - `business_id`, `customer_id`
  - `barber_id`, `service_id`
  - `appointment_date`, `start_time`, `end_time`
  - `status` (`confirmed`, `cancelled`, `rescheduled`, `completed`, `no_show`)
- Restriccion critica:
  - Unicidad de slot activo por barbero, fecha y hora con indice parcial `uniq_active_barber_slot`.

### `conversation_sessions`

- Estado conversacional por cliente.
- Restriccion: `unique (business_id, phone)`.
- `context_json` guarda contexto del flujo (slots ofrecidos, servicio, fecha, etc.).
- `expires_at` maneja TTL de 30 minutos.

### `message_logs`

- Auditoria de mensajes inbound/outbound.
- Campos clave: `direction`, `raw_text`, `normalized_text`, `transcript`, `intent`, `provider_message_id`, `payload_json`.
- Restriccion critica:
  - Indice unico parcial `uniq_inbound_provider_message` para `direction = inbound`.

## Relaciones

- `businesses 1:N customers`
- `businesses 1:N appointments`
- `customers 1:N appointments`
- `businesses 1:N conversation_sessions`
- `businesses 1:N message_logs`

## Contrato de estado conversacional

Estados soportados:

- `idle`
- `awaiting_service_selection`
- `awaiting_date_selection`
- `awaiting_barber_selection`
- `awaiting_slot_selection`
- `awaiting_booking_confirmation`
- `awaiting_cancel_confirmation`
- `awaiting_reschedule_date`
- `awaiting_reschedule_slot`
- `awaiting_name_confirmation`

Prioridad de enrutamiento:

1. Si hay sesion activa y mensaje compatible, manda `state`.
2. Si no, usar `intent` detectado.

## Contrato de mensaje normalizado inbound

```json
{
  "business_phone": "+549351...",
  "customer_phone": "+549351...",
  "message_type": "text",
  "incoming_text_normalized": "hola quiero turno manana",
  "provider_message_id": "wamid.xxx",
  "timestamp": "2026-03-26T10:00:00Z",
  "business_config": {},
  "session": {},
  "intent": "book_appointment",
  "entities": {}
}
```

## Reglas de consistencia

- No confirmar turno sin revalidar disponibilidad.
- No reprocesar inbound duplicado.
- No calcular disponibilidad con IA.
- Mostrar horas en timezone del negocio.

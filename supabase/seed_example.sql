-- Example seed data for local testing and human review
-- Replace phone numbers and sheet_id in real environments

insert into businesses (id, name, whatsapp_phone, timezone, sheet_id, active)
values
  (
    '11111111-1111-1111-1111-111111111111',
    'Barberia Norte',
    '+5493510000001',
    'America/Argentina/Cordoba',
    'google-sheet-id-demo-001',
    true
  )
on conflict (whatsapp_phone) do update
set
  name = excluded.name,
  timezone = excluded.timezone,
  sheet_id = excluded.sheet_id,
  active = excluded.active;

insert into customers (id, business_id, phone, name, notes, last_seen_at)
values
  (
    '22222222-2222-2222-2222-222222222221',
    '11111111-1111-1111-1111-111111111111',
    '+5493510000101',
    'Nicolas',
    'Prefiere turno por la tarde',
    now()
  ),
  (
    '22222222-2222-2222-2222-222222222222',
    '11111111-1111-1111-1111-111111111111',
    '+5493510000102',
    'Lucia',
    null,
    now()
  )
on conflict (business_id, phone) do update
set
  name = excluded.name,
  notes = excluded.notes,
  last_seen_at = excluded.last_seen_at;

insert into conversation_sessions (business_id, phone, state, context_json, expires_at)
values
  (
    '11111111-1111-1111-1111-111111111111',
    '+5493510000101',
    'awaiting_slot_selection',
    '{
      "intent": "book_appointment",
      "service_id": "2",
      "service_name": "Corte + barba",
      "requested_date": "2026-03-27",
      "requested_period": "afternoon",
      "offered_slots": [
        {"slot_id": "tmp1", "barber_id": "1", "barber_name": "Juan", "date": "2026-03-27", "start": "16:00", "end": "17:00"},
        {"slot_id": "tmp2", "barber_id": "2", "barber_name": "Pedro", "date": "2026-03-27", "start": "16:30", "end": "17:30"}
      ]
    }'::jsonb,
    now() + interval '30 minutes'
  )
on conflict (business_id, phone) do update
set
  state = excluded.state,
  context_json = excluded.context_json,
  expires_at = excluded.expires_at;

insert into appointments (
  id,
  business_id,
  customer_id,
  barber_id,
  barber_name_snapshot,
  service_id,
  service_name_snapshot,
  appointment_date,
  start_time,
  end_time,
  status,
  source,
  reminder_sent_day,
  reminder_sent_before
)
values
  (
    '33333333-3333-3333-3333-333333333331',
    '11111111-1111-1111-1111-111111111111',
    '22222222-2222-2222-2222-222222222221',
    '1',
    'Juan',
    '1',
    'Corte clasico',
    '2026-03-27',
    '16:00',
    '16:45',
    'confirmed',
    'whatsapp',
    false,
    false
  ),
  (
    '33333333-3333-3333-3333-333333333332',
    '11111111-1111-1111-1111-111111111111',
    '22222222-2222-2222-2222-222222222222',
    '2',
    'Pedro',
    '3',
    'Barba',
    '2026-03-27',
    '17:00',
    '17:30',
    'confirmed',
    'whatsapp',
    false,
    false
  )
on conflict (id) do update
set
  status = excluded.status,
  reminder_sent_day = excluded.reminder_sent_day,
  reminder_sent_before = excluded.reminder_sent_before,
  updated_at = now();

insert into message_logs (
  business_id,
  phone,
  direction,
  message_type,
  raw_text,
  normalized_text,
  transcript,
  intent,
  provider_message_id,
  payload_json
)
values
  (
    '11111111-1111-1111-1111-111111111111',
    '+5493510000101',
    'inbound',
    'text',
    'Hola quiero turno para manana',
    'hola quiero turno para manana',
    null,
    'book_appointment',
    'wamid.seed.inbound.001',
    '{"source":"seed_example","kind":"inbound"}'::jsonb
  ),
  (
    '11111111-1111-1111-1111-111111111111',
    '+5493510000101',
    'outbound',
    'text',
    'Perfecto, te paso horarios disponibles',
    'perfecto te paso horarios disponibles',
    null,
    'book_appointment',
    'wamid.seed.outbound.001',
    '{"source":"seed_example","kind":"outbound"}'::jsonb
  )
on conflict do nothing;

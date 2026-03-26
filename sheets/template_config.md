# Google Sheets Template Config (MVP)

Este archivo documenta la estructura esperada del Google Sheet por negocio.

## Reglas generales

- No cambiar los nombres de hojas.
- No borrar columnas obligatorias.
- `timezone` debe ser IANA (ej: `America/Argentina/Cordoba`).
- `active` y flags booleanos: usar `true` o `false`.
- Horas en formato `HH:mm`.
- Fechas en formato `YYYY-MM-DD`.

## Hoja `config_general`

| key | value |
| --- | --- |
| business_name | Barberia Norte |
| address | Av. Siempre Viva 123 |
| google_maps_link | https://maps.google.com/... |
| timezone | America/Argentina/Cordoba |
| currency_symbol | $ |
| booking_slot_step_min | 15 |
| max_booking_days_ahead | 30 |
| min_hours_before_booking | 2 |
| cancellation_limit_hours | 3 |
| welcome_message | Hola, soy el asistente de la barberia. |
| reminder_message_template | Hola {nombre}, te recordamos tu turno de hoy a las {hora}. |
| payments_info | Efectivo y transferencia |
| audio_enabled | true |
| openai_enabled | true |

## Hoja `services`

| service_id | name | duration_min | price | active | description |
| --- | --- | --- | --- | --- | --- |
| 1 | Corte clasico | 45 | 9000 | true | |
| 2 | Corte + barba | 60 | 13000 | true | |
| 3 | Barba | 30 | 6000 | true | |

## Hoja `barbers`

| barber_id | name | active | priority | services_csv |
| --- | --- | --- | --- | --- |
| 1 | Juan | true | 1 | 1,2,3 |
| 2 | Pedro | true | 2 | 1,3 |

## Hoja `weekly_schedule`

| barber_id | weekday | active | start_time | end_time | break_start | break_end |
| --- | --- | --- | --- | --- | --- | --- |
| 1 | monday | true | 09:00 | 19:00 | 13:00 | 14:00 |
| 1 | tuesday | true | 09:00 | 19:00 | 13:00 | 14:00 |
| 1 | wednesday | true | 09:00 | 19:00 | 13:00 | 14:00 |
| 1 | thursday | true | 09:00 | 19:00 | 13:00 | 14:00 |
| 1 | friday | true | 09:00 | 19:00 | 13:00 | 14:00 |
| 1 | saturday | true | 09:00 | 14:00 | | |
| 1 | sunday | false | | | | |
| 2 | monday | true | 10:00 | 20:00 | 13:30 | 14:30 |

Valores permitidos para `weekday`:

`monday`, `tuesday`, `wednesday`, `thursday`, `friday`, `saturday`, `sunday`

## Hoja `date_overrides`

| date | barber_id | closed_all_day | start_block | end_block | reason |
| --- | --- | --- | --- | --- | --- |
| 2026-04-02 | ALL | true | | | Feriado |
| 2026-04-10 | 2 | false | 14:00 | 18:00 | Medico |

Reglas:

- `barber_id = ALL` aplica a todo el local.
- Si `closed_all_day = true`, ignorar `start_block` y `end_block`.

## Hoja `faq`

| intent | title | response | active |
| --- | --- | --- | --- |
| ask_prices | Precios | {prices_list} | true |
| ask_location | Direccion | {address} - {maps_link} | true |
| ask_hours | Horarios | {schedule_text} | true |
| ask_payment | Medios de pago | {payments_info} | true |

## Checklist de carga

- Cargar `sheet_id` en tabla `businesses`.
- Verificar que exista al menos un servicio activo.
- Verificar que exista al menos un barbero activo.
- Verificar que cada barbero tenga `services_csv` valido.

-- PRD MVP schema for WhatsApp Barber Assistant
-- PostgreSQL / Supabase compatible

create extension if not exists pgcrypto;

create or replace function set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

create table if not exists businesses (
  id uuid primary key default gen_random_uuid(),
  name text not null,
  whatsapp_phone text not null unique,
  timezone text not null default 'America/Argentina/Cordoba',
  sheet_id text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint businesses_name_non_empty check (length(trim(name)) > 0),
  constraint businesses_phone_non_empty check (length(trim(whatsapp_phone)) > 0)
);

create table if not exists customers (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses(id) on delete cascade,
  phone text not null,
  name text,
  notes text,
  last_seen_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (business_id, phone),
  constraint customers_phone_non_empty check (length(trim(phone)) > 0)
);

create table if not exists appointments (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses(id) on delete cascade,
  customer_id uuid not null references customers(id) on delete restrict,
  barber_id text not null,
  barber_name_snapshot text,
  service_id text not null,
  service_name_snapshot text,
  appointment_date date not null,
  start_time time not null,
  end_time time not null,
  status text not null default 'confirmed'
    check (status in ('confirmed', 'cancelled', 'rescheduled', 'completed', 'no_show')),
  source text not null default 'whatsapp',
  notes text,
  reminder_sent_day boolean not null default false,
  reminder_sent_before boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint appointments_time_window check (end_time > start_time)
);

create table if not exists conversation_sessions (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses(id) on delete cascade,
  phone text not null,
  state text not null default 'idle',
  context_json jsonb not null default '{}'::jsonb,
  expires_at timestamptz not null default (now() + interval '30 minutes'),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (business_id, phone)
);

create table if not exists message_logs (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references businesses(id) on delete cascade,
  phone text not null,
  direction text not null check (direction in ('inbound', 'outbound')),
  message_type text,
  raw_text text,
  normalized_text text,
  transcript text,
  intent text,
  provider_message_id text,
  payload_json jsonb,
  created_at timestamptz not null default now()
);

create index if not exists idx_customers_business_id on customers(business_id);
create index if not exists idx_appointments_business_id on appointments(business_id);
create index if not exists idx_appointments_customer_id on appointments(customer_id);
create index if not exists idx_appointments_date_status on appointments(appointment_date, status);
create index if not exists idx_appointments_business_date on appointments(business_id, appointment_date);
create index if not exists idx_sessions_phone on conversation_sessions(business_id, phone);
create index if not exists idx_sessions_expires_at on conversation_sessions(expires_at);
create index if not exists idx_logs_phone on message_logs(business_id, phone);
create index if not exists idx_logs_business_created_at on message_logs(business_id, created_at);

create unique index if not exists uniq_active_barber_slot
  on appointments (business_id, barber_id, appointment_date, start_time)
  where status in ('confirmed', 'no_show', 'completed');

create unique index if not exists uniq_inbound_provider_message
  on message_logs (business_id, provider_message_id, direction)
  where provider_message_id is not null and direction = 'inbound';

drop trigger if exists trg_businesses_updated_at on businesses;
create trigger trg_businesses_updated_at
before update on businesses
for each row execute function set_updated_at();

drop trigger if exists trg_customers_updated_at on customers;
create trigger trg_customers_updated_at
before update on customers
for each row execute function set_updated_at();

drop trigger if exists trg_appointments_updated_at on appointments;
create trigger trg_appointments_updated_at
before update on appointments
for each row execute function set_updated_at();

drop trigger if exists trg_sessions_updated_at on conversation_sessions;
create trigger trg_sessions_updated_at
before update on conversation_sessions
for each row execute function set_updated_at();

-- =====================================================================
-- paqueteapp · esquema completo para un proyecto Supabase NUEVO
-- Ejecutar UNA vez en: Supabase > SQL Editor > New query > Run
-- Es re-ejecutable: usa IF NOT EXISTS / OR REPLACE / DROP IF EXISTS.
-- Derivado del código de la app (modelos + supabase_service.dart).
-- =====================================================================

-- ─── 1. TABLAS ───────────────────────────────────────────────────────

-- Perfil de cada usuario de auth (la app lo inserta tras signUp)
create table if not exists public.profiles (
  id          uuid primary key references auth.users(id) on delete cascade,
  "Nombre"    text not null default '',
  "RolUsr"    text not null default 'Paquetero',   -- 'Admin' | 'Paquetero'
  "Telefono"  text,
  "ClaveFolio" text unique                          -- ej. MX-A01 (generada por la app)
);

-- Lugares / destinos de recolección con su precio por kg
create table if not exists public.lugares (
  "idClav"    text primary key,
  "Nombre"    text not null,
  "Pais"      text not null default '',
  "Precio"    numeric not null default 0,
  "Color"     text not null default '',
  statuslug   boolean not null default true
);

-- Viajes (grupos)
create table if not exists public."Grupos" (
  "IdGrupo"            text primary key,          -- clave generada (año+mes+letras)
  "NombreGrup"         text not null,
  destino              text not null default 'US' check (destino in ('MX','US')),
  "FechIni"            timestamptz not null,
  "FechFin"            timestamptz not null,
  status               int  not null default 1,   -- 1 activo, 2 finalizado, 3 cancelado
  "FecCrea"            timestamptz not null default now(),
  "modoBodega"         boolean not null default false,
  "bodegaActivadoAt"   timestamptz
);
-- Si la tabla ya existía de antes:
alter table public."Grupos" add column if not exists destino text not null default 'US';

create table if not exists public."Clientes" (
  "idClien"   text primary key default gen_random_uuid()::text,
  "Nombre"    text not null,
  "ClavDest"  text,                                -- lugar (idClav)
  "Direccion" text not null default '',
  "Telefono"  text not null default ''
);

-- Paquetes. La app filtra siempre por (idPaq, GrupoId) => PK compuesta.
create table if not exists public."Paquetes" (
  "idPaq"        text not null,
  "GrupoId"      text not null references public."Grupos"("IdGrupo") on update cascade,
  "LugarId"      text,
  "creoId"       text,
  "ClienteId"    text,
  "ClienteNom"   text not null default '',
  "TelCli"       text not null default '',
  "ClienteDir"   text not null default '',
  "Productos"    jsonb not null default '[]'::jsonb,
  "Observa"      text not null default '',
  "Peso"         numeric not null default 0,
  "Total"        numeric not null default 0,
  "StatusP"      int not null default 1,           -- 1 Recogido … 6 Cancelado
  "ClavIdEnvia"  text,
  "NombreEnvia"  text not null default '',
  "TelEnvia"     text not null default '',
  "fotsPaq"      text,                             -- URLs separadas por coma
  -- bloqueo colaborativo de edición
  editando_por   text,
  editando_nom   text,
  editando_at    timestamptz,
  -- revisión / aprobación
  "revisadoPor"  text,
  "revisadoNom"  text,
  "revisadoAt"   timestamptz,
  primary key ("idPaq","GrupoId")
);

create index if not exists paquetes_grupo_idx  on public."Paquetes"("GrupoId");
create index if not exists paquetes_lugar_idx  on public."Paquetes"("GrupoId","LugarId");
create index if not exists paquetes_status_idx on public."Paquetes"("GrupoId","StatusP");

-- ─── 1b. CANDADO: el destino de un viaje no cambia si ya tiene paquetes ─
create or replace function public.grupo_destino_bloqueado()
returns trigger language plpgsql as $$
begin
  if new.destino is distinct from old.destino
     and exists (select 1 from public."Paquetes" where "GrupoId" = old."IdGrupo") then
    raise exception 'El viaje % ya tiene paquetes: no se puede cambiar su destino', old."IdGrupo";
  end if;
  return new;
end $$;
drop trigger if exists trigger_destino_bloqueado on public."Grupos";
create trigger trigger_destino_bloqueado
before update of destino on public."Grupos"
for each row execute function public.grupo_destino_bloqueado();

-- ─── 2. MODO BODEGA: AUTO-DESACTIVACIÓN (5 horas) ────────────────────
-- Dos piezas:
--  a) trigger: el SERVIDOR pone bodegaActivadoAt (así no depende del reloj
--     del teléfono) y limpia el campo al apagar.
--  b) pg_cron: cada minuto apaga las bodegas vencidas AUNQUE nadie toque la
--     fila. El UPDATE llega por Realtime a los clientes conectados.

drop trigger  if exists trigger_desactivar_bodega on public."Grupos";
drop function if exists public.desactivar_bodega_vencida() cascade;
drop function if exists public.bodega_before_update() cascade;

create or replace function public.bodega_before_update()
returns trigger language plpgsql as $$
begin
  if new."modoBodega" is true and coalesce(old."modoBodega", false) is false then
    new."bodegaActivadoAt" := now();                 -- reloj del servidor
  elsif new."modoBodega" is false then
    new."bodegaActivadoAt" := null;
  elsif new."modoBodega" is true
        and new."bodegaActivadoAt" is not null
        and new."bodegaActivadoAt" + interval '5 hours' <= now() then
    new."modoBodega" := false;                       -- venció
    new."bodegaActivadoAt" := null;
  end if;
  return new;
end $$;

create trigger trigger_bodega_before_update
before update on public."Grupos"
for each row execute function public.bodega_before_update();

-- Trigger también al insertar con modoBodega = true
create or replace function public.bodega_before_insert()
returns trigger language plpgsql as $$
begin
  if new."modoBodega" is true then new."bodegaActivadoAt" := now(); end if;
  return new;
end $$;
drop trigger if exists trigger_bodega_before_insert on public."Grupos";
create trigger trigger_bodega_before_insert
before insert on public."Grupos"
for each row execute function public.bodega_before_insert();

create or replace function public.desactivar_bodegas_vencidas()
returns void language sql security definer set search_path = public as $$
  update public."Grupos"
     set "modoBodega" = false, "bodegaActivadoAt" = null
   where "modoBodega" = true
     and "bodegaActivadoAt" is not null
     and "bodegaActivadoAt" + interval '5 hours' <= now();
$$;

-- pg_cron: si falla aquí, actívalo en Database > Extensions > pg_cron y
-- vuelve a correr SOLO este bloque.
create extension if not exists pg_cron;
select cron.unschedule('bodega_auto_off')
  where exists (select 1 from cron.job where jobname = 'bodega_auto_off');
select cron.schedule('bodega_auto_off', '* * * * *',
                     $$select public.desactivar_bodegas_vencidas();$$);

-- ─── 3. REALTIME ─────────────────────────────────────────────────────
-- Para que la app/web reciban cambios al instante (modo bodega, status…)
do $$
begin
  begin alter publication supabase_realtime add table public."Grupos";   exception when duplicate_object then null; end;
  begin alter publication supabase_realtime add table public."Paquetes"; exception when duplicate_object then null; end;
end $$;
alter table public."Grupos"   replica identity full;
alter table public."Paquetes" replica identity full;

-- ─── 4. SEGURIDAD (RLS) ──────────────────────────────────────────────
-- Base razonable: solo usuarios con sesión pueden leer/escribir.
-- Endurecer después por rol si hace falta (Admin vs Paquetero).

create or replace function public.es_admin()
returns boolean language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles
                 where id = auth.uid() and "RolUsr" in ('Admin','Administrador'));
$$;

alter table public.profiles   enable row level security;
alter table public.lugares    enable row level security;
alter table public."Grupos"   enable row level security;
alter table public."Clientes" enable row level security;
alter table public."Paquetes" enable row level security;

do $$
declare t text;
begin
  foreach t in array array['lugares','"Grupos"','"Clientes"','"Paquetes"'] loop
    execute format('drop policy if exists "auth_all" on public.%s', t);
    execute format('create policy "auth_all" on public.%s for all to authenticated using (true) with check (true)', t);
  end loop;
end $$;

drop policy if exists "profiles_select" on public.profiles;
drop policy if exists "profiles_insert" on public.profiles;
drop policy if exists "profiles_update" on public.profiles;
drop policy if exists "profiles_delete" on public.profiles;
create policy "profiles_select" on public.profiles for select to authenticated using (true);
create policy "profiles_insert" on public.profiles for insert to authenticated
  with check (id = auth.uid() or public.es_admin());
create policy "profiles_update" on public.profiles for update to authenticated
  using (id = auth.uid() or public.es_admin());
create policy "profiles_delete" on public.profiles for delete to authenticated
  using (public.es_admin());

-- ─── 5. STORAGE (fotos de paquetes) ──────────────────────────────────
insert into storage.buckets (id, name, public)
values ('fotos', 'fotos', true)
on conflict (id) do nothing;

drop policy if exists "fotos_read"   on storage.objects;
drop policy if exists "fotos_insert" on storage.objects;
drop policy if exists "fotos_update" on storage.objects;
drop policy if exists "fotos_delete" on storage.objects;
create policy "fotos_read"   on storage.objects for select using (bucket_id = 'fotos');
create policy "fotos_insert" on storage.objects for insert to authenticated with check (bucket_id = 'fotos');
create policy "fotos_update" on storage.objects for update to authenticated using (bucket_id = 'fotos');
create policy "fotos_delete" on storage.objects for delete to authenticated using (bucket_id = 'fotos');

-- ─── 6. PRIMER ADMIN ─────────────────────────────────────────────────
-- 1) Authentication > Users > Add user (email + password).
-- 2) Copia su UUID y ejecuta (cambia los valores):
-- insert into public.profiles (id, "Nombre", "RolUsr", "ClaveFolio")
-- values ('PEGA-AQUI-EL-UUID', 'Tu nombre', 'Admin', 'MX-A01');

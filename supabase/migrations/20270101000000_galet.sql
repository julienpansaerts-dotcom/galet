-- Un schéma à part, que l'API publique de Supabase n'expose pas : seule la fonction « galet » y accède.
create schema galet;

create table galet.personnes (
  id uuid primary key default gen_random_uuid(),
  nom text not null check (char_length(nom) between 1 and 30),
  cle bytea not null check (octet_length(cle) = 32),          -- clé publique, pour chiffrer la voix
  empreinte bytea not null unique,                             -- SHA-256 du secret, jamais le secret
  jeton text,                                                  -- où réveiller son iPhone
  jeton_test boolean not null default false,
  cree timestamptz not null default now()
);
create index on galet.personnes (cree);

create table galet.invitations (
  code text primary key,
  de uuid not null references galet.personnes on delete cascade,
  expire timestamptz not null default now() + interval '1 day'
);
create index on galet.invitations (de);

-- Une amitié, c'est deux lignes : a → b et b → a.
create table galet.liens (
  a uuid not null references galet.personnes on delete cascade,
  b uuid not null references galet.personnes on delete cascade,
  primary key (a, b),
  check (a <> b)
);
create index on galet.liens (b);

create table galet.messages (
  id uuid primary key,
  de uuid not null references galet.personnes on delete cascade,
  vers uuid not null references galet.personnes on delete cascade,
  cree timestamptz not null default now()
);
create index on galet.messages (vers, cree);
create index on galet.messages (de, cree);
create index on galet.messages (cree);

create table galet.morceaux (
  message uuid not null references galet.messages on delete cascade,
  rang smallint not null check (rang between 0 and 199),
  dernier boolean not null,
  voix bytea not null check (octet_length(voix) <= 16384),
  primary key (message, rang)
);

alter table galet.personnes enable row level security;
alter table galet.invitations enable row level security;
alter table galet.liens enable row level security;
alter table galet.messages enable row level security;
alter table galet.morceaux enable row level security;

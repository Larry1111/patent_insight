create table if not exists source_files (
    name            text primary key,          -- ipg260616_r1.zip
    doc_type        text not null check (doc_type in ('grant', 'application')),
    week            date not null,             -- publication date in the file name
    revision        int  not null,
    fields          text[] not null,           -- fields this file was read for
    total_documents int  not null,             -- every patent in the file, not only ours
    field_documents int  not null,
    loaded_at       timestamptz not null default now(),
    unique (doc_type, week)                    -- only the newest revision of a week is kept
);

create table if not exists documents (
    id                 text primary key,       -- US12392834B2
    doc_type           text not null check (doc_type in ('grant', 'application')),
    kind               text not null,
    application_number text not null,          -- links an application to its later grant
    filed_on           date,
    published_on       date not null,
    source_week        date not null,
    title              text not null,
    abstract           text not null,
    cpc                text[] not null         -- H01M10/0525, main code first
);
create index if not exists documents_published on documents (published_on);
create index if not exists documents_filed on documents (filed_on);
create index if not exists documents_application on documents (application_number);
create index if not exists documents_source on documents (doc_type, source_week);

create table if not exists document_fields (
    document_id text not null references documents on delete cascade,
    field       text not null,
    primary key (field, document_id)
);
-- false for patents on the edge of the field, such as fuel cells within batteries
alter table document_fields add column if not exists core boolean not null default true;
create index if not exists document_fields_document on document_fields (document_id);

create table if not exists claims (            -- independent claims only, to save space
    document_id text not null references documents on delete cascade,
    position    int  not null,
    text        text not null,
    primary key (document_id, position)
);

create table if not exists parties (           -- names exactly as printed, not yet merged
    document_id text not null references documents on delete cascade,
    role        text not null check (role in ('assignee', 'applicant')),
    position    int  not null,
    name        text not null,
    country     text,
    primary key (document_id, role, position)
);
create index if not exists parties_name on parties (name);

-- The tables below are worked out from the ones above after every update.

create table if not exists company_names (     -- printed name -> company
    name    text primary key,
    company text not null,
    organisation boolean not null              -- false when it looks like a person's name
);

create table if not exists document_companies ( -- who owns each patent; joint owners each get a row
    document_id text not null references documents on delete cascade,
    company     text not null,
    primary key (company, document_id)
);
create index if not exists document_companies_document on document_companies (document_id);

create table if not exists topics (
    field    text not null,
    name     text not null,
    kind     text not null check (kind in ('topic', 'use')),
    position int  not null,
    primary key (field, name)
);

create table if not exists document_topics (
    field       text not null,
    topic       text not null,
    document_id text not null references documents on delete cascade,
    primary key (field, topic, document_id)
);
create index if not exists document_topics_document on document_topics (document_id);

-- Hosted databases such as Supabase can serve tables over the web. This keeps every table private:
-- only the role that owns them can read or change them.
do $$
declare t text;
begin
    for t in select c.relname from pg_class c
             where c.relnamespace = current_schema()::regnamespace and c.relkind = 'r'
               and not c.relrowsecurity and pg_has_role(c.relowner, 'member') loop
        execute format('alter table %I enable row level security', t);
    end loop;
end $$;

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
    background         text not null,          -- start of the description, up to the summary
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
create index if not exists document_fields_document on document_fields (document_id);

create table if not exists claims (
    document_id text not null references documents on delete cascade,
    position    int  not null,
    independent boolean not null,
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

create or replace view weekly_volume as
select f.field, d.doc_type, d.published_on as week, count(*) as documents
from documents d join document_fields f on f.document_id = d.id
group by 1, 2, 3;

-- Outbox table activity check: verify rows are being written recently

\echo '--- Outbox table activity check (all schemas) ---'
\echo 'This checks whether rows are being inserted into outbox tables across all schemas.'
\echo

\prompt 'Table name [outbox]: ' cartreo_table
\prompt 'Show rows newer than UTC timestamp (YYYY-MM-DD HH24:MI:SS), blank = last 15 minutes: ' cartreo_since_input

select case when :'cartreo_table' = '' then 'outbox' else :'cartreo_table' end as cartreo_table \gset
select case
         when :'cartreo_since_input' = '' then (now() - interval '15 minutes')::timestamptz::text
         else :'cartreo_since_input'
       end as cartreo_since \gset

with table_candidates as (
  select
    n.nspname as schema_name,
    c.relname as table_name
  from pg_class c
  join pg_namespace n
    on n.oid = c.relnamespace
  where c.relkind in ('r', 'p')
    and c.relname = :'cartreo_table'
    and n.nspname not in ('pg_catalog', 'information_schema')
), tables_with_created_at as (
  select
    tc.schema_name,
    tc.table_name
  from table_candidates tc
  join information_schema.columns ic
    on ic.table_schema = tc.schema_name
   and ic.table_name = tc.table_name
   and ic.column_name = 'created_at'
)
select exists (select 1 from tables_with_created_at) as cartreo_table_exists \gset

\if :cartreo_table_exists
  \echo
  \echo 'Target table name:' :cartreo_table
  \echo 'Matching tables (all schemas, with created_at):'
  with table_candidates as (
    select
      n.nspname as schema_name,
      c.relname as table_name
    from pg_class c
    join pg_namespace n
      on n.oid = c.relnamespace
    where c.relkind in ('r', 'p')
      and c.relname = :'cartreo_table'
      and n.nspname not in ('pg_catalog', 'information_schema')
  ), tables_with_created_at as (
    select
      tc.schema_name,
      tc.table_name
    from table_candidates tc
    join information_schema.columns ic
      on ic.table_schema = tc.schema_name
     and ic.table_name = tc.table_name
     and ic.column_name = 'created_at'
  )
  select format('%I.%I', schema_name, table_name) as table_fqname
  from tables_with_created_at
  order by table_fqname;

  \echo
  \echo 'Time filter (UTC): created_at >' :cartreo_since
  \echo
  \echo 'Recent row count by schema.table:'

  with table_candidates as (
    select
      n.nspname as schema_name,
      c.relname as table_name
    from pg_class c
    join pg_namespace n
      on n.oid = c.relnamespace
    where c.relkind in ('r', 'p')
      and c.relname = :'cartreo_table'
      and n.nspname not in ('pg_catalog', 'information_schema')
  ), tables_with_created_at as (
    select
      tc.schema_name,
      tc.table_name
    from table_candidates tc
    join information_schema.columns ic
      on ic.table_schema = tc.schema_name
     and ic.table_name = tc.table_name
     and ic.column_name = 'created_at'
  )
  select format(
    'select %L as table_fqname, count(*) as recent_rows from %I.%I where created_at > %L::timestamptz;',
    format('%I.%I', schema_name, table_name),
    schema_name,
    table_name,
    :'cartreo_since'
  )
  from tables_with_created_at
  order by schema_name, table_name \gexec

  \echo
  \echo 'Distinct target_topic summary (if column exists):'
  with table_candidates as (
    select
      n.nspname as schema_name,
      c.relname as table_name
    from pg_class c
    join pg_namespace n
      on n.oid = c.relnamespace
    where c.relkind in ('r', 'p')
      and c.relname = :'cartreo_table'
      and n.nspname not in ('pg_catalog', 'information_schema')
  ), tables_with_created_at as (
    select
      tc.schema_name,
      tc.table_name
    from table_candidates tc
    join information_schema.columns ic
      on ic.table_schema = tc.schema_name
     and ic.table_name = tc.table_name
     and ic.column_name = 'created_at'
  ), tables_with_topic as (
    select
      twc.schema_name,
      twc.table_name
    from tables_with_created_at twc
    join information_schema.columns ic
      on ic.table_schema = twc.schema_name
     and ic.table_name = twc.table_name
     and ic.column_name = 'target_topic'
  ), tables_with_topic_and_key as (
    select
      twt.schema_name,
      twt.table_name
    from tables_with_topic twt
    join information_schema.columns ic
      on ic.table_schema = twt.schema_name
     and ic.table_name = twt.table_name
     and ic.column_name = 'aggregate_key'
  )
  select format(
    'select %L as table_fqname, target_topic, count(*) as rows_count, min(created_at) as oldest_created_at, max(created_at) as newest_created_at from %I.%I where created_at > %L::timestamptz group by target_topic order by rows_count desc, newest_created_at desc;',
    format('%I.%I', schema_name, table_name),
    schema_name,
    table_name,
    :'cartreo_since'
  )
  from tables_with_topic
  order by schema_name, table_name \gexec

  \echo
  \echo 'Distinct target_topic + aggregate_key counts (if both columns exist):'
  with table_candidates as (
    select
      n.nspname as schema_name,
      c.relname as table_name
    from pg_class c
    join pg_namespace n
      on n.oid = c.relnamespace
    where c.relkind in ('r', 'p')
      and c.relname = :'cartreo_table'
      and n.nspname not in ('pg_catalog', 'information_schema')
  ), tables_with_created_at as (
    select
      tc.schema_name,
      tc.table_name
    from table_candidates tc
    join information_schema.columns ic
      on ic.table_schema = tc.schema_name
     and ic.table_name = tc.table_name
     and ic.column_name = 'created_at'
  ), tables_with_topic as (
    select
      twc.schema_name,
      twc.table_name
    from tables_with_created_at twc
    join information_schema.columns ic
      on ic.table_schema = twc.schema_name
     and ic.table_name = twc.table_name
     and ic.column_name = 'target_topic'
  ), tables_with_topic_and_key as (
    select
      twt.schema_name,
      twt.table_name
    from tables_with_topic twt
    join information_schema.columns ic
      on ic.table_schema = twt.schema_name
     and ic.table_name = twt.table_name
     and ic.column_name = 'aggregate_key'
  )
  select format(
    'select %L as table_fqname, target_topic, count(*) as rows_count, count(distinct aggregate_key) as distinct_aggregate_keys, max(created_at) as newest_created_at from %I.%I where created_at > %L::timestamptz group by target_topic order by rows_count desc, distinct_aggregate_keys desc;',
    format('%I.%I', schema_name, table_name),
    schema_name,
    table_name,
    :'cartreo_since'
  )
  from tables_with_topic_and_key
  order by schema_name, table_name \gexec

  \echo
  \echo 'Latest rows per table (up to 20 each):'
  with table_candidates as (
    select
      n.nspname as schema_name,
      c.relname as table_name
    from pg_class c
    join pg_namespace n
      on n.oid = c.relnamespace
    where c.relkind in ('r', 'p')
      and c.relname = :'cartreo_table'
      and n.nspname not in ('pg_catalog', 'information_schema')
  ), tables_with_created_at as (
    select
      tc.schema_name,
      tc.table_name
    from table_candidates tc
    join information_schema.columns ic
      on ic.table_schema = tc.schema_name
     and ic.table_name = tc.table_name
     and ic.column_name = 'created_at'
  )
  select format(
    'select %L as table_fqname, t.* from %I.%I t where t.created_at > %L::timestamptz order by t.created_at desc limit 20;',
    format('%I.%I', schema_name, table_name),
    schema_name,
    table_name,
    :'cartreo_since'
  )
  from tables_with_created_at
  order by schema_name, table_name \gexec
\else
  \echo
  \echo 'ERROR: no table named' :cartreo_table 'with a created_at column was found in non-system schemas.'
\endif
\echo
\echo 'Tip: if your schema is npt, this now checks npt.outbox automatically.'

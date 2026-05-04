-- Table details: partitions, parent/child, sizes, stats (prompt for schema.table or name)

\echo '--- Table details (partitions, sizes, stats) ---'
\echo 'Enter schema.table, or table name only (searches non-system schemas).'
\echo 'Default when blank: align1 (for automation / smoke tests).'
\echo

\prompt 'Table (schema.table or name) [align1]: ' td1_raw

select case
         when :'td1_raw' = '' then 'align1'
         else trim(both from :'td1_raw')
       end as td1_q \gset

with inp as (
  select :'td1_q'::text as q
),
parsed as (
  select
    case
      when position('.' in q) > 0 then nullif(split_part(q, '.', 1), '')
      else null
    end as schema_hint,
    case
      when position('.' in q) > 0 then nullif(split_part(q, '.', 2), '')
      else q
    end as rel_hint
  from inp
),
candidates as (
  select
    c.oid as table_oid,
    n.nspname as schema_name,
    c.relname as table_name,
    c.relkind as relkind,
    c.relispartition as is_partition
  from pg_class as c
  inner join pg_namespace as n
    on n.oid = c.relnamespace
  cross join parsed as p
  where
    c.relkind in ('r', 'p')
    and n.nspname not in ('pg_catalog', 'information_schema')
    and (
      (p.schema_hint is not null and n.nspname = p.schema_hint and c.relname = p.rel_hint)
      or (p.schema_hint is null and c.relname = p.rel_hint)
    )
),
ranked as (
  select
    c.*,
    count(*) over () as cand_count,
    row_number() over (
      order by
        case when c.schema_name = 'public' then 0 else 1 end,
        c.schema_name,
        c.table_name
    ) as pick_rn
  from candidates as c
),
picked as (
  select * from ranked where pick_rn = 1
)
select
  exists (select 1 from picked) as td1_found,
  (select cand_count from picked limit 1) as td1_cand_count,
  (select cand_count > 1 from picked limit 1) as td1_multi,
  (select format('%I.%I', schema_name, table_name) from picked limit 1) as td1_fqname,
  (select table_oid from picked limit 1) as td1_oid \gset

\if :td1_found
  \echo
  \echo 'Resolved table:' :td1_fqname
  \if :td1_multi
    \echo 'NOTE:' :td1_cand_count 'objects matched; showing the first (public first, then name order).'
  \endif
  \echo

  \echo '== Identity =='
  select
    c.oid::regclass::text as table_fqname,
    c.relkind as relkind,
    case c.relkind
      when 'r' then 'ordinary table'
      when 'p' then 'partitioned table'
      else c.relkind::text
    end as relkind_label,
    c.relispartition as is_leaf_partition
  from pg_class as c
  where c.oid = :td1_oid::oid
  ;

  \echo
  \echo '== Sizes =='
  select
    pg_size_pretty(pg_total_relation_size(c.oid)) as total_size,
    pg_size_pretty(pg_relation_size(c.oid)) as heap_size,
    pg_size_pretty(pg_indexes_size(c.oid)) as indexes_size,
    pg_size_pretty(
      case
        when c.reltoastrelid <> 0::oid then pg_total_relation_size(c.reltoastrelid)
        else 0::bigint
      end
    ) as toast_size,
    c.reltuples::bigint as reltuples_estimate
  from pg_class as c
  where c.oid = :td1_oid::oid
  ;

  \echo
  \echo '== Partition key (partitioned parent only) =='
  select pg_get_partkeydef(c.oid) as partition_key_def
  from pg_class as c
  where c.oid = :td1_oid::oid
    and c.relkind = 'p'
  ;

  \echo
  \echo '== Partition strategy / hash columns (pg_partitioned_table) =='
  select
    ppt.partstrat as part_strategy,
    case ppt.partstrat
      when 'l' then 'list'
      when 'r' then 'range'
      when 'h' then 'hash'
      else ppt.partstrat::text
    end as part_strategy_label,
    ppt.partnatts as key_column_count,
    (
      select string_agg(a.attname, ', ' order by ord.ordinality)
      from unnest(ppt.partattrs::smallint[]) with ordinality as ord (attnum, ordinality)
      join pg_attribute as a
        on a.attrelid = ppt.partrelid
       and a.attnum = ord.attnum
       and not a.attisdropped
    ) as key_columns
  from pg_partitioned_table as ppt
  where ppt.partrelid = :td1_oid::oid
  ;

  \echo
  \echo '== Child partitions (direct children of this table) =='
  select
    n.nspname as partition_schema,
    c.relname as partition_name,
    c.relkind as relkind,
    pg_get_expr(c.relpartbound, c.oid, true) as partition_bound,
    pg_size_pretty(pg_total_relation_size(c.oid)) as total_size,
    c.reltuples::bigint as reltuples_estimate
  from pg_inherits as i
  inner join pg_class as c
    on c.oid = i.inhrelid
  inner join pg_namespace as n
    on n.oid = c.relnamespace
  where i.inhparent = :td1_oid::oid
  order by
    n.nspname,
    c.relname
  ;

  \echo
  \echo '== Parent (if this relation is a partition) =='
  select
    pn.nspname as parent_schema,
    pc.relname as parent_name,
    pg_get_partkeydef(pc.oid) as parent_partition_key,
    pg_get_expr(c.relpartbound, c.oid, true) as this_partition_bound
  from pg_inherits as i
  inner join pg_class as pc
    on pc.oid = i.inhparent
  inner join pg_namespace as pn
    on pn.oid = pc.relnamespace
  inner join pg_class as c
    on c.oid = i.inhrelid
  where i.inhrelid = :td1_oid::oid
  ;

  \echo
  \echo '== Stats (pg_stat_all_tables) =='
  select
    s.seq_scan,
    s.seq_tup_read,
    s.idx_scan,
    s.idx_tup_fetch,
    s.n_tup_ins,
    s.n_tup_upd,
    s.n_tup_del,
    s.n_live_tup,
    s.n_dead_tup,
    s.last_vacuum,
    s.last_autovacuum,
    s.last_analyze,
    s.last_autoanalyze
  from pg_stat_all_tables as s
  where s.relid = :td1_oid::oid
  ;

  \echo
  \echo '== Indexes =='
  select
    ic.oid::regclass::text as index_name,
    ix.indisunique as is_unique,
    ix.indisprimary as is_primary,
    pg_size_pretty(pg_relation_size(ic.oid)) as index_size,
    pg_get_indexdef(ix.indexrelid) as index_def
  from pg_index as ix
  inner join pg_class as ic
    on ic.oid = ix.indexrelid
  where ix.indrelid = :td1_oid::oid
  order by
    ix.indisprimary desc,
    pg_relation_size(ic.oid) desc
  ;

\else
  \echo
  \echo 'ERROR: no table matched input' :'td1_q' '(non-system schemas, relkind r or p).'
\endif

\echo

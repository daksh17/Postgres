-- Replication slots: list, type, active/inactive, WAL retained, standbys, connector (logical) slots

\echo '--- Replication slots (pg_replication_slots) ---'
select
  slot_name,
  plugin,
  slot_type,
  database,
  case when active then 'active' else 'inactive' end as active,
  restart_lsn,
  confirmed_flush_lsn,
  case
    when pg_is_in_recovery() then null
    else pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn)
  end as wal_retained_bytes,
  case
    when pg_is_in_recovery() then null
    else pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn))
  end as wal_retained_pretty,
  temporary as is_temporary
from pg_replication_slots
order by slot_name;

\echo
\echo '--- Replication slots: summary (inactive slots retain WAL until used or dropped) ---'
select
  slot_type,
  case when active then 'active' else 'inactive' end as status,
  count(*) as count,
  case
    when not pg_is_in_recovery()
      then pg_size_pretty(sum(pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn))::bigint)
    else null
  end as total_wal_retained
from pg_replication_slots
group by 1, 2
order by 1, 2;

\echo
\echo '--- Connector / logical replication slots (Debezium, Kafka Connect, pgoutput, etc.) ---'
select
  slot_name,
  plugin,
  database,
  case when active then 'active' else 'inactive (connector down?)' end as active,
  restart_lsn,
  confirmed_flush_lsn,
  case
    when pg_is_in_recovery() then null
    else pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn))
  end as wal_retained
from pg_replication_slots
where slot_type = 'logical'
order by slot_name;

\echo
\echo '--- Replication: connected standbys (pg_stat_replication) ---'
select
  application_name,
  client_addr,
  state,
  sync_state,
  sent_lsn,
  write_lsn,
  flush_lsn,
  replay_lsn,
  pg_wal_lsn_diff(sent_lsn, replay_lsn) as replay_lag_bytes,
  pg_size_pretty(pg_wal_lsn_diff(sent_lsn, replay_lsn)) as replay_lag_pretty
from pg_stat_replication
order by application_name;

\echo
\echo '--- Exists any replication slot? (quick check) ---'
select exists (select 1 from pg_replication_slots) as has_replication_slots;

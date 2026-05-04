-- ZDP (Zero Downtime) pre-upgrade check: long-running queries, DDL, blocking, LISTEN, holdable cursors, SSL, connector replication slots

\echo '======================================================'
\echo 'ZDP PRE-UPGRADE CHECK'
\echo '======================================================'

-- ------------------------------------------------------
\echo '1) Long-running queries (>5 minutes)'
-- ------------------------------------------------------
SELECT pid,
       usename,
       datname,
       now() - query_start AS duration,
       state,
       query
FROM pg_stat_activity
WHERE state != 'idle'
  AND now() - query_start > interval '5 minutes'
ORDER BY duration DESC;


-- ------------------------------------------------------
\echo '2) Active DDL statements'
-- ------------------------------------------------------
SELECT pid,
       usename,
       datname,
       state,
       query
FROM pg_stat_activity
WHERE state != 'idle'
  AND query ~* '(ALTER|CREATE|DROP|TRUNCATE)'
ORDER BY pid;


-- ------------------------------------------------------
\echo '3) Blocking sessions'
-- ------------------------------------------------------
SELECT a.pid,
       a.usename,
       a.datname,
       pg_blocking_pids(a.pid) AS blocked_by,
       a.query
FROM pg_stat_activity a
WHERE cardinality(pg_blocking_pids(a.pid)) > 0;


-- ------------------------------------------------------
\echo '4) LISTEN sessions (heuristic)'
-- ------------------------------------------------------
SELECT pid,
       usename,
       datname,
       state,
       query
FROM pg_stat_activity
WHERE query ~* '\bLISTEN\b';


-- ------------------------------------------------------
\echo '5) Holdable cursors (WITH HOLD)'
-- ------------------------------------------------------
-- Run this only if pg_cursors exists (Aurora usually has it). Ignore error on other setups.
SELECT name,
       statement,
       is_holdable
FROM pg_cursors
WHERE is_holdable = true;


-- ------------------------------------------------------
\echo '6) Connector / logical replication slots (Debezium, Kafka Connect, etc.)'
-- ------------------------------------------------------
SELECT
  slot_name,
  plugin,
  database,
  case when active then 'active' else 'inactive (connector down?)' end as status,
  restart_lsn,
  confirmed_flush_lsn,
  case
    when pg_is_in_recovery() then null
    else pg_size_pretty(pg_wal_lsn_diff(pg_current_wal_lsn(), restart_lsn))
  end as wal_retained
FROM pg_replication_slots
WHERE slot_type = 'logical'
ORDER BY slot_name;


-- ------------------------------------------------------
\echo '7) All replication slots summary (physical + logical)'
-- ------------------------------------------------------
SELECT
  slot_type,
  case when active then 'active' else 'inactive' end as status,
  count(*) as count
FROM pg_replication_slots
GROUP BY 1, 2
ORDER BY 1, 2;


-- ------------------------------------------------------
\echo '8) SSL / TLS protocol check (if pg_stat_ssl exists)'
-- ------------------------------------------------------
SELECT 'Uncomment the SELECT in this file to match your pg_stat_ssl columns (version / ssl_version / ssl)' AS note;


\echo '======================================================'
\echo 'ZDP CHECK COMPLETE'
\echo '======================================================'

-- ---------------------------------------------------------------------------
-- 004_operations.sql — alarm history, logbook, shift plan, audit trail,
--                      dashboards, and the whole year 2025 of alarms and
--                      logbook
--
-- Needs 001 (users), 002 (assets…) and 003 (telemetry).
--
-- Generated rows get deterministic ids from pg_temp.seed_uuid(key), so a
-- re-run finds them and ON CONFLICT DO NOTHING skips them. Times are relative
-- to the first run; re-runs add the shift plan for new days. The fixed
-- periods are the shift plan's September to November 2026, fully staffed,
-- and the year 2025 at the end of this file.
--
-- Shifts are planned in SHIFT_TIME_ZONE below (a "06:00" morning shift is
-- 06:00 there). Change it to plan in another zone.
-- ---------------------------------------------------------------------------

-- Deterministic UUID v4 from a key (sets the version and variant nibbles).
CREATE OR REPLACE FUNCTION pg_temp.seed_uuid(key text) RETURNS uuid
LANGUAGE sql IMMUTABLE AS $$
  SELECT (substr(h, 1, 12) || '4' || substr(h, 14, 3) || '8' || substr(h, 18, 15))::uuid
  FROM (SELECT md5(key) AS h) s
$$;

-- Deterministic pseudo-random integer in [0, modulo).
CREATE OR REPLACE FUNCTION pg_temp.seed_int(key text, modulo int) RETURNS int
LANGUAGE sql IMMUTABLE AS $$
  SELECT ('x' || substr(md5(key), 1, 7))::bit(28)::int % modulo
$$;

-- `4.5 m`, `1`, `0.14 mg/L` — readings as the alarm evaluator writes them.
CREATE OR REPLACE FUNCTION pg_temp.reading(v float8, unit text) RETURNS text
LANGUAGE sql IMMUTABLE AS $$
  SELECT CASE WHEN r LIKE '%.%' THEN rtrim(rtrim(r, '0'), '.') ELSE r END || coalesce(' ' || unit, '')
  FROM (SELECT round(v::numeric, 2)::text AS r) s
$$;

-- ─── Alarm history ──────────────────────────────────────────────────────────
-- ~90 alarms over two weeks on reporting devices. A few rules fire far more
-- often than the rest, as in any real plant. The most recent four are still
-- open in different states.

WITH operators AS (
  SELECT id, name, row_number() OVER (ORDER BY email) - 1 AS k, count(*) OVER () AS total
  FROM users WHERE is_active
),
defs AS (
  SELECT d.id, d.tag_id, d.name, d.condition, d.threshold, d.deadband, d.severity,
         t.name AS tag_name, t.unit, coalesce(t.min_value, 0) AS min_v, coalesce(t.max_value, 100) AS max_v,
         dev.asset_id, row_number() OVER (ORDER BY d.id) AS k, count(*) OVER () AS n
  FROM alarm_definitions d
  JOIN tags t ON t.id = d.tag_id
  JOIN devices dev ON dev.id = t.device_id
  WHERE d.is_enabled AND dev.status = 'ONLINE'
),
picked AS (
  SELECT
    n,
    CASE n
      WHEN 1 THEN '40000000-0000-4000-8000-000000000010'::uuid -- High turbidity: ACTIVE
      WHEN 2 THEN '40000000-0000-4000-8000-000000000001'::uuid -- Wet well high: ACKNOWLEDGED
      WHEN 3 THEN '40000000-0000-4000-8000-000000000005'::uuid -- Pump 1 fault: CLEARED
      WHEN 4 THEN '40000000-0000-4000-8000-000000000011'::uuid -- Low chlorine: CLEARED
    END AS forced,
    -- Skewed towards the first rules: the "bad actors" of the top-alarms report.
    1 + floor(power(pg_temp.seed_int('def' || n, 10000) / 10000.0, 2.2) * (SELECT max(k) FROM defs))::int AS k,
    (date_bin('15 minutes', now(), TIMESTAMPTZ '2000-01-01 00:00:00+00') AT TIME ZONE 'UTC')
      - make_interval(mins => 15 * (n * 14 + pg_temp.seed_int('jitter' || n, 12))) AS raised_at,
    15 * (1 + pg_temp.seed_int('duration' || n, 10)) AS minutes_active,
    3 + pg_temp.seed_int('ack' || n, 80) AS minutes_to_ack,
    pg_temp.seed_int('who' || n, 1000) AS who
  FROM generate_series(1, 90) AS n
),
occurrences AS (
  SELECT
    p.n, p.raised_at, p.minutes_active, p.minutes_to_ack, p.who,
    d.id AS definition_id, d.tag_id, d.asset_id, d.name, d.condition, d.threshold, d.severity,
    d.tag_name, d.unit,
    CASE d.condition
      WHEN 'ABOVE' THEN d.threshold + (d.max_v - d.min_v) * 0.03
      WHEN 'BELOW' THEN d.threshold - (d.max_v - d.min_v) * 0.03
      ELSE d.threshold
    END AS trigger_value,
    CASE d.condition
      WHEN 'ABOVE' THEN d.threshold - d.deadband - (d.max_v - d.min_v) * 0.05
      WHEN 'BELOW' THEN d.threshold + d.deadband + (d.max_v - d.min_v) * 0.05
      WHEN 'EQUAL' THEN 1 - d.threshold
      ELSE d.threshold
    END AS clear_value
  FROM picked p
  JOIN defs d ON d.id = coalesce(p.forced, (SELECT id FROM defs WHERE defs.k = p.k))
)
INSERT INTO alarms (
  id, definition_id, tag_id, asset_id, severity, state, message, trigger_value, clear_value,
  raised_at, cleared_at, acknowledged_at, acknowledged_by_id, acknowledge_note, updated_at
)
SELECT
  pg_temp.seed_uuid('alarm-' || o.n),
  o.definition_id, o.tag_id, o.asset_id, o.severity,
  (CASE o.n WHEN 1 THEN 'ACTIVE' WHEN 2 THEN 'ACKNOWLEDGED' WHEN 3 THEN 'CLEARED' WHEN 4 THEN 'CLEARED' ELSE 'CLOSED' END)::"AlarmState",
  o.name || ': ' || o.tag_name || ' '
    || CASE o.condition WHEN 'ABOVE' THEN 'above' WHEN 'BELOW' THEN 'below' WHEN 'EQUAL' THEN 'equal to' ELSE 'not equal to' END
    || ' ' || pg_temp.reading(o.threshold, o.unit) || ' (' || pg_temp.reading(o.trigger_value, o.unit) || ')',
  o.trigger_value,
  CASE WHEN o.n IN (1, 2) THEN NULL ELSE o.clear_value END,
  o.raised_at,
  CASE WHEN o.n IN (1, 2) THEN NULL ELSE o.raised_at + make_interval(mins => o.minutes_active) END,
  CASE WHEN o.n IN (1, 3, 4) THEN NULL ELSE o.raised_at + make_interval(mins => o.minutes_to_ack) END,
  CASE WHEN o.n IN (1, 3, 4) THEN NULL ELSE (SELECT id FROM operators WHERE k = o.who % operators.total) END,
  CASE WHEN o.n IN (1, 3, 4) THEN NULL
       ELSE (ARRAY['Crew dispatched', 'Known issue, monitoring', NULL, 'Reset locally', NULL, NULL])[1 + o.who % 6] END,
  now()
FROM occurrences o
ON CONFLICT (id) DO NOTHING;

-- Two alarms on devices that stopped reporting, so nothing will clear them.
INSERT INTO alarms (
  id, definition_id, tag_id, asset_id, severity, state, message, trigger_value,
  raised_at, acknowledged_at, acknowledged_by_id, acknowledge_note, updated_at
)
VALUES
  (pg_temp.seed_uuid('alarm-bridge-strain'), '40000000-0000-4000-8000-000000000016', '30000000-0000-4000-8000-000000000030',
   '10000000-0000-4000-8000-000000000008', 'CRITICAL', 'ACKNOWLEDGED',
   'Deck strain limit: Deck strain above 450 µε (468 µε)', 468,
   (now() AT TIME ZONE 'UTC') - INTERVAL '7 hours', (now() AT TIME ZONE 'UTC') - INTERVAL '6 hours 40 minutes',
   (SELECT id FROM users WHERE email = 'noah.bennett@example.com'),
   'Traffic police informed; heavy vehicles diverted. Unit lost comms right after.', now()),
  (pg_temp.seed_uuid('alarm-tank1-level'), '40000000-0000-4000-8000-000000000019', '30000000-0000-4000-8000-000000000032',
   '10000000-0000-4000-8000-000000000013', 'CRITICAL', 'ACTIVE',
   'Tank 1 high level: Tank 1 level above 5.5 m (5.71 m)', 5.71,
   (now() AT TIME ZONE 'UTC') - INTERVAL '2 days 1 hour', NULL, NULL, NULL, now())
ON CONFLICT (id) DO NOTHING;

-- The alarms this file owns. Timeline and audit rows below are generated for
-- these only: alarms raised live already wrote their own.
CREATE TEMP TABLE seeded_alarms ON COMMIT DROP AS
SELECT pg_temp.seed_uuid('alarm-' || n) AS id FROM generate_series(1, 90) AS n
UNION ALL SELECT pg_temp.seed_uuid('alarm-bridge-strain')
UNION ALL SELECT pg_temp.seed_uuid('alarm-tank1-level');

-- Make the charts agree with the history: the readings of each seeded alarm's
-- active period sit on the value that tripped it. Readings already on it are
-- skipped: Postgres rewrites every row an UPDATE matches, even with the same
-- value, so a re-run would otherwise leave dead copies behind each time.
UPDATE measurements m
SET value = a.trigger_value
FROM alarms a
WHERE a.id IN (SELECT id FROM seeded_alarms)
  AND m.tag_id = a.tag_id
  AND m.ts >= a.raised_at AT TIME ZONE 'UTC'
  AND m.ts < coalesce(a.cleared_at, a.raised_at + INTERVAL '15 minutes') AT TIME ZONE 'UTC'
  AND m.value <> a.trigger_value;

-- ─── Logbook: the timeline of every seeded alarm ────────────────────────────

INSERT INTO logbook_entries (id, category, severity, title, body, occurred_at, asset_id, alarm_id, author_id, updated_at)
SELECT pg_temp.seed_uuid('log-raised-' || a.id), 'ALARM',
       (CASE a.severity WHEN 'CRITICAL' THEN 'CRITICAL' WHEN 'HIGH' THEN 'CRITICAL'
                        WHEN 'MEDIUM' THEN 'WARNING' WHEN 'LOW' THEN 'WARNING' ELSE 'INFO' END)::"LogSeverity",
       'Alarm raised: ' || d.name, a.message, a.raised_at, a.asset_id, a.id, NULL, now()
FROM alarms a JOIN alarm_definitions d ON d.id = a.definition_id
WHERE a.id IN (SELECT id FROM seeded_alarms)
ON CONFLICT (id) DO NOTHING;

INSERT INTO logbook_entries (id, category, severity, title, body, occurred_at, asset_id, alarm_id, author_id, updated_at)
SELECT pg_temp.seed_uuid('log-ack-' || a.id), 'ALARM', 'INFO',
       'Alarm acknowledged: ' || d.name,
       'Acknowledged by ' || u.name || coalesce(': ' || a.acknowledge_note, '.'),
       a.acknowledged_at, a.asset_id, a.id, NULL, now()
FROM alarms a
JOIN alarm_definitions d ON d.id = a.definition_id
JOIN users u ON u.id = a.acknowledged_by_id
WHERE a.acknowledged_at IS NOT NULL AND a.id IN (SELECT id FROM seeded_alarms)
ON CONFLICT (id) DO NOTHING;

INSERT INTO logbook_entries (id, category, severity, title, body, occurred_at, asset_id, alarm_id, author_id, updated_at)
SELECT pg_temp.seed_uuid('log-cleared-' || a.id), 'ALARM', 'INFO',
       'Alarm cleared: ' || d.name,
       t.name || ' back to ' || pg_temp.reading(a.clear_value, t.unit) || '.',
       a.cleared_at, a.asset_id, a.id, NULL, now()
FROM alarms a
JOIN alarm_definitions d ON d.id = a.definition_id
JOIN tags t ON t.id = a.tag_id
WHERE a.cleared_at IS NOT NULL AND a.clear_value IS NOT NULL AND a.id IN (SELECT id FROM seeded_alarms)
ON CONFLICT (id) DO NOTHING;

-- ─── Logbook: what people wrote ─────────────────────────────────────────────

INSERT INTO logbook_entries (id, category, severity, title, body, occurred_at, asset_id, author_id, updated_at)
SELECT pg_temp.seed_uuid('note-' || v.k), v.category::"LogbookCategory", v.severity::"LogSeverity", v.title, v.body,
       (now() AT TIME ZONE 'UTC') - v.ago, v.asset_id::uuid, (SELECT id FROM users WHERE email = v.email), now()
FROM (VALUES
  (1, 'SHIFT', 'INFO', 'Handover: night to morning',
   'Quiet night. Pump 2 on standby, reservoir at 4.1 m. Chlorine analyser flushed at 04:30.',
   INTERVAL '3 hours', NULL, 'liam.carter@example.com'),
  (2, 'NOTE', 'WARNING', 'Turbidity creeping up at Northgate',
   'Up since the rain this morning. Operations asked to watch the filters; lab sample taken.',
   INTERVAL '4 hours', '10000000-0000-4000-8000-000000000005', 'sofia.reyes@example.com'),
  (3, 'MAINTENANCE', 'INFO', 'Lift pump 1 pulled for inspection',
   'Impeller wear suspected. Controller set to maintenance; PS-02 running on the bypass until tomorrow.',
   INTERVAL '1 day', '10000000-0000-4000-8000-000000000012', 'noah.bennett@example.com'),
  (4, 'NOTE', 'CRITICAL', 'Bridge monitoring unit not reporting',
   'No data from BMU-001 since the strain alarm. Field visit booked; assume the last reading holds.',
   INTERVAL '5 hours', '10000000-0000-4000-8000-000000000008', 'noah.bennett@example.com'),
  (5, 'MAINTENANCE', 'WARNING', 'Tank 1 radar sensor faulty',
   'Reading stuck high. Dosing switched to manual; replacement sensor ordered.',
   INTERVAL '1 day 20 hours', '10000000-0000-4000-8000-000000000013', 'ava.mitchell@example.com'),
  (6, 'SHIFT', 'INFO', 'Handover: afternoon to night',
   'Wet well high level acknowledged, level falling. No open work orders.',
   INTERVAL '11 hours', NULL, 'sofia.reyes@example.com'),
  (7, 'NOTE', 'INFO', 'Storm warning for the weekend',
   'Met office expects 40+ mm/h bursts. PS-02 on-call to check the overflow screens beforehand.',
   INTERVAL '2 days 6 hours', '10000000-0000-4000-8000-000000000007', 'ava.mitchell@example.com'),
  (8, 'MAINTENANCE', 'INFO', 'Pump 1 drive firmware updated',
   'ACS880 to 3.1.0; no parameter changes. Test run OK.',
   INTERVAL '4 days 2 hours', '10000000-0000-4000-8000-000000000010', 'liam.carter@example.com'),
  (9, 'SHIFT', 'INFO', 'Handover: morning to afternoon',
   'Reservoir refill finished. Pump 1 fault earlier was a false trip; reset locally.',
   INTERVAL '3 days 8 hours', NULL, 'liam.carter@example.com'),
  (10, 'NOTE', 'INFO', 'Chlorine dosing set point raised',
   'From 0.8 to 0.9 mg/L at the treatment works after the low-residual alarms last week.',
   INTERVAL '6 days', '10000000-0000-4000-8000-000000000005', 'ava.mitchell@example.com'),
  (11, 'MAINTENANCE', 'INFO', 'Reservoir level transmitter calibrated',
   'Two-point check against the staff gauge, within 1 cm.',
   INTERVAL '8 days', '10000000-0000-4000-8000-000000000004', 'noah.bennett@example.com'),
  (12, 'SHIFT', 'INFO', 'Handover: night to morning',
   'Intrusion alarm at PS-01 at 02:10 was the security patrol. Nothing else to report.',
   INTERVAL '9 days 3 hours', NULL, 'sofia.reyes@example.com'),
  (13, 'NOTE', 'WARNING', 'Harbor station wet well rising during tides',
   'High water pushes infiltration up; expect more PS-02 high level alarms around spring tide.',
   INTERVAL '11 days', '10000000-0000-4000-8000-000000000006', 'liam.carter@example.com'),
  (14, 'MAINTENANCE', 'INFO', 'Weather logger batteries replaced',
   NULL,
   INTERVAL '13 days', '10000000-0000-4000-8000-000000000007', 'noah.bennett@example.com')
) AS v(k, category, severity, title, body, ago, asset_id, email)
ON CONFLICT (id) DO NOTHING;

-- ─── Shift plan ─────────────────────────────────────────────────────────────
-- Three operators rotate weekly through morning, afternoon and night; Ava
-- supervises weekday mornings; the admin covers weekend on-call.
-- From a week back to three weeks ahead of whenever the seed runs, and every
-- day from 2026-09-01 to 2026-11-30, in the plant time zone (SHIFT_TIME_ZONE,
-- which seed.ts hands over as a setting). Each person's week on one shift is
-- a series. The night operator nine days ahead is left out, so the calendar
-- has a staffing gap to show, unless that day falls in the fully staffed
-- months: there every staffing target is met.

WITH params AS (
  SELECT COALESCE(NULLIF(current_setting('app.shift_time_zone', true), ''), 'Europe/Budapest') AS tz,
         DATE '2026-09-01' AS staffed_from,
         DATE '2026-11-30' AS staffed_to
),
days AS (
  SELECT d::date AS day
  FROM params, generate_series((now() AT TIME ZONE tz)::date - 7, (now() AT TIME ZONE tz)::date + 21, INTERVAL '1 day') AS d
  UNION
  SELECT d::date
  FROM params, generate_series(staffed_from, staffed_to, INTERVAL '1 day') AS d
),
crew AS (
  SELECT id, row_number() OVER (ORDER BY email) - 1 AS k
  FROM users
  WHERE email IN ('liam.carter@example.com', 'sofia.reyes@example.com', 'noah.bennett@example.com')
),
plan AS (
  -- Operators, every day.
  SELECT days.day, t.id AS template_id, c.id AS user_id, 'OPERATOR' AS role
  FROM days
  CROSS JOIN (VALUES
    ('50000000-0000-4000-8000-000000000001'::uuid, 0),
    ('50000000-0000-4000-8000-000000000002'::uuid, 1),
    ('50000000-0000-4000-8000-000000000003'::uuid, 2)
  ) AS slot(template_id, idx)
  JOIN shift_templates t ON t.id = slot.template_id
  JOIN crew c ON c.k = (slot.idx + extract(week FROM days.day)::int) % 3
  UNION ALL
  -- Supervisor, weekday mornings.
  SELECT days.day, '50000000-0000-4000-8000-000000000001', u.id, 'SUPERVISOR'
  FROM days JOIN users u ON u.email = 'ava.mitchell@example.com'
  WHERE extract(isodow FROM days.day) BETWEEN 1 AND 5
  UNION ALL
  -- On-call, weekends.
  SELECT days.day, '50000000-0000-4000-8000-000000000004', u.id, 'ON_CALL'
  FROM days JOIN users u ON u.email = 'admin@example.com'
  WHERE extract(isodow FROM days.day) IN (6, 7)
)
INSERT INTO shift_assignments (id, series_id, template_id, user_id, role, starts_at, ends_at, notes, created_by_id, updated_at)
SELECT
  pg_temp.seed_uuid('shift-' || p.day || '-' || p.template_id || '-' || p.user_id),
  pg_temp.seed_uuid('series-' || p.template_id || '-' || p.user_id || '-' || p.role || '-'
    || extract(isoyear FROM p.day) || '-' || extract(week FROM p.day)),
  p.template_id, p.user_id, p.role::"ShiftRole",
  -- Local wall-clock start and end in the plan's zone, stored as UTC. The end
  -- is wall-clock too: a night shift ends at 06:00 even when the clocks change.
  ((p.day + t.start_time::time) AT TIME ZONE params.tz) AT TIME ZONE 'UTC',
  ((p.day + t.start_time::time + make_interval(mins => t.duration_minutes)) AT TIME ZONE params.tz) AT TIME ZONE 'UTC',
  NULL,
  (SELECT id FROM users WHERE email = 'admin@example.com'),
  now()
FROM plan p
JOIN shift_templates t ON t.id = p.template_id
CROSS JOIN params
WHERE NOT (p.template_id = '50000000-0000-4000-8000-000000000003' AND p.role = 'OPERATOR'
           AND p.day = (now() AT TIME ZONE params.tz)::date + 9
           AND p.day NOT BETWEEN params.staffed_from AND params.staffed_to)
-- No conflict target: besides re-runs (same id), this also skips a seeded
-- shift that would overlap one somebody scheduled by hand since.
ON CONFLICT DO NOTHING;

-- ─── Audit trail ────────────────────────────────────────────────────────────
-- The configuration work that set the plant up, then every acknowledgement.

INSERT INTO audit_logs (id, actor_id, action, entity_type, entity_id, summary, changes, created_at)
SELECT pg_temp.seed_uuid('audit-setup-' || v.k), (SELECT id FROM users WHERE email = v.email), v.action,
       v.entity_type::"AuditEntityType", v.entity_id::uuid, v.summary, v.changes::jsonb,
       (now() AT TIME ZONE 'UTC') - v.ago
FROM (VALUES
  (1, 'admin@example.com', 'asset.create', 'ASSET', '10000000-0000-4000-8000-000000000003',
   'Created site Riverside Pumping Station (PS-01)', '{"code": "PS-01", "type": "SITE"}', INTERVAL '20 days'),
  (2, 'admin@example.com', 'device.create', 'DEVICE', '20000000-0000-4000-8000-000000000001',
   'Added device PS-01 RTU (RTU-PS01-001) to Riverside Pumping Station', '{"protocol": "MODBUS_TCP"}', INTERVAL '20 days'),
  (3, 'ava.mitchell@example.com', 'alarm_definition.create', 'ALARM_DEFINITION', '40000000-0000-4000-8000-000000000011',
   'Created alarm rule “Low chlorine residual” on Free chlorine', '{"condition": "BELOW", "threshold": 0.2, "severity": "CRITICAL"}', INTERVAL '19 days'),
  (4, 'ava.mitchell@example.com', 'alarm_definition.update', 'ALARM_DEFINITION', '40000000-0000-4000-8000-000000000001',
   'Updated alarm rule “Wet well high level”', '{"threshold": {"from": 4.2, "to": 4.5}, "deadband": {"from": 0, "to": 0.2}}', INTERVAL '10 days'),
  (5, 'ava.mitchell@example.com', 'alarm_definition.update', 'ALARM_DEFINITION', '40000000-0000-4000-8000-000000000018',
   'Updated alarm rule “Water temperature high”', '{"isEnabled": {"from": true, "to": false}}', INTERVAL '9 days'),
  (6, 'noah.bennett@example.com', 'device.update', 'DEVICE', '20000000-0000-4000-8000-000000000007',
   'Updated device Lift pump 1 controller (PC-PS02-P1)', '{"status": {"from": "ONLINE", "to": "MAINTENANCE"}}', INTERVAL '1 day'),
  (7, 'admin@example.com', 'shift_template.create', 'SHIFT_TEMPLATE', '50000000-0000-4000-8000-000000000004',
   'Created shift “Weekend on-call” (08:00, 12 h)', NULL, INTERVAL '18 days')
) AS v(k, email, action, entity_type, entity_id, summary, changes, ago)
ON CONFLICT (id) DO NOTHING;

INSERT INTO audit_logs (id, actor_id, action, entity_type, entity_id, summary, changes, created_at)
SELECT pg_temp.seed_uuid('audit-ack-' || a.id), a.acknowledged_by_id, 'alarm.acknowledge', 'ALARM', a.id,
       'Acknowledged “' || a.message || '”',
       jsonb_build_object('state', jsonb_build_object('from', 'ACTIVE', 'to', 'ACKNOWLEDGED'))
         || CASE WHEN a.acknowledge_note IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('note', a.acknowledge_note) END,
       a.acknowledged_at
FROM alarms a
WHERE a.acknowledged_at IS NOT NULL AND a.acknowledged_by_id IS NOT NULL AND a.id IN (SELECT id FROM seeded_alarms)
ON CONFLICT (id) DO NOTHING;

-- ─── Dashboards ─────────────────────────────────────────────────────────────
-- A shared operations overview (admin) and a personal one (Liam).
-- Widget configs match WIDGET_CONFIG_SCHEMAS in @gen-ui/shared.

INSERT INTO dashboards (id, owner_id, name, is_shared, updated_at)
VALUES
  ('60000000-0000-4000-8000-000000000001', (SELECT id FROM users WHERE email = 'admin@example.com'),
   'Operations overview', true, now()),
  ('60000000-0000-4000-8000-000000000002', (SELECT id FROM users WHERE email = 'liam.carter@example.com'),
   'Riverside pumps', false, now())
ON CONFLICT (id) DO NOTHING;

INSERT INTO dashboard_widgets (id, dashboard_id, type, title, position, width, height, config, updated_at)
VALUES
  ('61000000-0000-4000-8000-000000000001', '60000000-0000-4000-8000-000000000001', 'KPI', 'Open alarms', 0, 3, 1,
   '{"metric": "OPEN_ALARMS"}', now()),
  ('61000000-0000-4000-8000-000000000002', '60000000-0000-4000-8000-000000000001', 'KPI', 'Unacknowledged', 1, 3, 1,
   '{"metric": "UNACKNOWLEDGED_ALARMS"}', now()),
  ('61000000-0000-4000-8000-000000000003', '60000000-0000-4000-8000-000000000001', 'KPI', 'Devices offline', 2, 3, 1,
   '{"metric": "DEVICES_OFFLINE"}', now()),
  ('61000000-0000-4000-8000-000000000004', '60000000-0000-4000-8000-000000000001', 'KPI', 'Mean time to acknowledge', 3, 3, 1,
   '{"metric": "MTTA"}', now()),
  ('61000000-0000-4000-8000-000000000005', '60000000-0000-4000-8000-000000000001', 'ALARM_TABLE', 'Alarms needing attention', 4, 8, 2,
   '{"state": ["ACTIVE", "ACKNOWLEDGED", "CLEARED"], "pageSize": 6}', now()),
  ('61000000-0000-4000-8000-000000000006', '60000000-0000-4000-8000-000000000001', 'ON_DUTY', 'On duty now', 5, 4, 2,
   '{}', now()),
  ('61000000-0000-4000-8000-000000000007', '60000000-0000-4000-8000-000000000001', 'TIME_SERIES', 'Reservoir and wet well levels', 6, 8, 2,
   '{"tagIds": ["30000000-0000-4000-8000-000000000015", "30000000-0000-4000-8000-000000000004"], "range": "24h", "interval": "auto", "aggregate": "avg", "chartType": "line"}', now()),
  ('61000000-0000-4000-8000-000000000008', '60000000-0000-4000-8000-000000000001', 'TAG_VALUE', 'Free chlorine', 7, 4, 1,
   '{"tagId": "30000000-0000-4000-8000-000000000019", "range": "24h"}', now()),
  ('61000000-0000-4000-8000-000000000009', '60000000-0000-4000-8000-000000000001', 'TAG_VALUE', 'Turbidity', 8, 4, 1,
   '{"tagId": "30000000-0000-4000-8000-000000000018", "range": "24h"}', now()),
  ('61000000-0000-4000-8000-000000000010', '60000000-0000-4000-8000-000000000001', 'ALARM_TREND', 'Alarms per day', 9, 6, 2,
   '{"range": "7d", "interval": "day"}', now()),
  ('61000000-0000-4000-8000-000000000011', '60000000-0000-4000-8000-000000000001', 'TOP_ALARMS', 'Most frequent alarms', 10, 6, 2,
   '{"range": "30d", "groupBy": "definition", "limit": 5}', now()),
  ('61000000-0000-4000-8000-000000000012', '60000000-0000-4000-8000-000000000001', 'DEVICE_STATUS', 'Device status', 11, 4, 2,
   '{}', now()),
  ('61000000-0000-4000-8000-000000000013', '60000000-0000-4000-8000-000000000001', 'LOGBOOK_FEED', 'Latest in the logbook', 12, 8, 2,
   '{"pageSize": 6}', now()),

  ('61000000-0000-4000-8000-000000000021', '60000000-0000-4000-8000-000000000002', 'TIME_SERIES', 'Pump motor currents', 0, 8, 2,
   '{"tagIds": ["30000000-0000-4000-8000-000000000009", "30000000-0000-4000-8000-000000000013"], "range": "24h", "interval": "auto", "aggregate": "max", "chartType": "line"}', now()),
  ('61000000-0000-4000-8000-000000000022', '60000000-0000-4000-8000-000000000002', 'TAG_VALUE', 'Wet well level', 1, 4, 1,
   '{"tagId": "30000000-0000-4000-8000-000000000004", "range": "24h"}', now()),
  ('61000000-0000-4000-8000-000000000023', '60000000-0000-4000-8000-000000000002', 'TAG_VALUE', 'Discharge flow', 2, 4, 1,
   '{"tagId": "30000000-0000-4000-8000-000000000003", "range": "24h"}', now()),
  ('61000000-0000-4000-8000-000000000024', '60000000-0000-4000-8000-000000000002', 'ALARM_TABLE', 'PS-01 alarms, last 7 days', 3, 12, 2,
   '{"assetId": "10000000-0000-4000-8000-000000000003", "range": "7d", "pageSize": 5}', now())
ON CONFLICT (id) DO NOTHING;

-- ═══ 2025: a whole year of alarms and logbook ══════════════════════════════
-- Fixed history from 1 January to 31 December 2025, plant time
-- (SHIFT_TIME_ZONE), for testing long ranges: trends by month, a year's top
-- alarms, paging through thousands of rows, "what happened last March".
-- Every alarm is over (CLOSED): raised, acknowledged and cleared, with the
-- logbook timeline and audit records the app writes live. The year's
-- readings come from the end of 003; this section makes them agree: each
-- alarm's tag reads the trigger value while it is active, and a device that
-- was offline or in maintenance has a gap.
-- Changing a number below later keeps the rows already seeded: start clean
-- with `pnpm db:reset && pnpm db:seed`.

-- ─── 2025: the alarms ───────────────────────────────────────────────────────
-- Worked out once into a temporary table that every insert below reads.

CREATE TEMP TABLE alarms_2025 ON COMMIT DROP AS
WITH params AS (
  SELECT COALESCE(NULLIF(current_setting('app.shift_time_zone', true), ''), 'Europe/Budapest') AS tz
),
-- How many times each rule fired in each month, January to December. The
-- seasons show: rain, tides, storms and floods in autumn and winter, heat and
-- high demand in summer, cold at the bridge joint in winter. Two bad runs end
-- in a repair in the logbook below: Pump 1's drive (February, March) and the
-- dosing pump (September). Keep every number at 25 or below (see `timed`).
monthly (definition_id, per_month) AS (
  VALUES
    ('40000000-0000-4000-8000-000000000001'::uuid, ARRAY[10,  9, 14, 16, 12,  7,  5,  6,  9, 15, 18, 12]), -- Wet well high level
    ('40000000-0000-4000-8000-000000000002',       ARRAY[ 2,  2,  1,  2,  4,  7, 10,  9,  5,  2,  1,  2]), -- Wet well low level
    ('40000000-0000-4000-8000-000000000003',       ARRAY[ 0,  1,  0,  1,  0,  1,  2,  1,  0,  1,  0,  0]), -- Outlet overpressure
    ('40000000-0000-4000-8000-000000000004',       ARRAY[ 1,  1,  1,  2,  3,  5,  8,  7,  4,  2,  1,  1]), -- Low suction pressure
    ('40000000-0000-4000-8000-000000000005',       ARRAY[ 4,  9, 12,  3,  2,  3,  4,  3,  2,  3,  2,  3]), -- Pump 1 fault
    ('40000000-0000-4000-8000-000000000006',       ARRAY[ 1,  0,  1,  1,  0,  2,  1,  0,  1,  0,  1,  1]), -- Pump 2 fault
    ('40000000-0000-4000-8000-000000000007',       ARRAY[ 3,  7,  9,  2,  2,  5,  7,  6,  3,  2,  2,  2]), -- Pump 1 overcurrent
    ('40000000-0000-4000-8000-000000000008',       ARRAY[ 3,  2,  4,  5,  3,  1,  0,  0,  1,  2,  3,  4]), -- Reservoir overflow risk
    ('40000000-0000-4000-8000-000000000009',       ARRAY[ 0,  0,  0,  0,  1,  3,  6,  5,  1,  0,  0,  0]), -- Reservoir low level
    ('40000000-0000-4000-8000-000000000010',       ARRAY[ 8,  7, 12, 14, 10,  6,  5,  6,  9, 13, 16, 10]), -- High turbidity
    ('40000000-0000-4000-8000-000000000011',       ARRAY[ 2,  2,  2,  3,  5,  9, 13, 12,  7,  3,  2,  2]), -- Low chlorine residual
    ('40000000-0000-4000-8000-000000000012',       ARRAY[ 2,  1,  2,  3,  2,  3,  4,  3,  2,  2,  1,  2]), -- pH high
    ('40000000-0000-4000-8000-000000000013',       ARRAY[ 3,  2,  3,  2,  4,  3,  5,  1,  2,  3,  2,  4]), -- Intrusion detected
    ('40000000-0000-4000-8000-000000000014',       ARRAY[ 9,  7,  6,  3,  2,  1,  1,  1,  3,  6, 10, 11]), -- Storm-force wind
    ('40000000-0000-4000-8000-000000000015',       ARRAY[ 4,  3,  6,  8,  9,  7,  6,  5,  7, 10, 12,  6]), -- Heavy rainfall
    ('40000000-0000-4000-8000-000000000016',       ARRAY[ 0,  1,  0,  0,  1,  0,  1,  0,  0,  1,  0,  1]), -- Deck strain limit
    ('40000000-0000-4000-8000-000000000017',       ARRAY[12, 10, 13, 14, 11,  8,  7,  8, 12, 16, 20, 15]), -- PS-02 wet well high level
    ('40000000-0000-4000-8000-000000000018',       ARRAY[ 0,  0,  0,  0,  0,  3,  9,  7,  0,  0,  0,  0]), -- Water temperature high (on in summer)
    ('40000000-0000-4000-8000-000000000019',       ARRAY[ 1,  0,  1,  1,  0,  1,  0,  1,  0,  1,  1,  0]), -- Tank 1 high level
    ('40000000-0000-4000-8000-000000000020',       ARRAY[ 1,  1,  0,  1,  1,  2,  1,  1,  6,  0,  1,  0]), -- Dosing pump fault
    ('40000000-0000-4000-8000-000000000021',       ARRAY[ 2,  2,  3,  2,  2,  2,  3,  3,  3,  5,  6,  3]), -- Low sample flow
    ('40000000-0000-4000-8000-000000000022',       ARRAY[ 5,  4,  3,  2,  1,  0,  0,  1,  2,  4,  7,  6]), -- Storm surge
    ('40000000-0000-4000-8000-000000000023',       ARRAY[ 6,  5,  2,  1,  0,  0,  0,  0,  1,  3,  7,  0]), -- Station battery low (new battery in December)
    ('40000000-0000-4000-8000-000000000024',       ARRAY[ 6,  5,  2,  0,  0,  0,  0,  0,  0,  1,  3,  7]), -- Expansion joint gap high
    ('40000000-0000-4000-8000-000000000025',       ARRAY[ 1,  2,  6,  7,  3,  1,  0,  0,  1,  3,  6,  2])  -- River flood level
),
rules AS (
  SELECT d.id, d.name, d.condition, d.threshold, d.deadband, d.severity, d.tag_id,
         t.name AS tag_name, t.unit, dev.asset_id,
         coalesce(t.max_value, 100) - coalesce(t.min_value, 0) AS span
  FROM alarm_definitions d
  JOIN tags t ON t.id = d.tag_id
  JOIN devices dev ON dev.id = t.device_id
),
-- One row per alarm: the nth of a rule's n alarms in a month.
occurrences AS (
  SELECT m.definition_id, month_no, nth, m.per_month[month_no] AS n,
         make_date(2025, month_no, 1) AS month_start,
         (make_date(2025, month_no, 1) + INTERVAL '1 month')::date - make_date(2025, month_no, 1) AS days,
         'alarm-2025-' || m.definition_id || '-' || month_no || '-' || nth AS key
  FROM monthly m
  CROSS JOIN generate_series(1, 12) AS month_no
  CROSS JOIN LATERAL generate_series(1, m.per_month[month_no]) AS nth
),
-- The month is cut into n equal slots, and the nth alarm is raised at a random
-- minute in the first 90 % of the nth slot. The rest of the slot (2.5 hours
-- or more with 25 alarms a month) gives it time to be acknowledged and
-- cleared before the next one, and before the month ends.
timed AS (
  SELECT o.*,
         o.month_start + make_interval(mins => floor(
           o.days * 1440 * (o.nth - 1 + pg_temp.seed_int('at' || o.key, 900) / 1000.0) / o.n)::int) AS raised_local,
         10 + pg_temp.seed_int('active' || o.key, 140) AS minutes_active,      -- 10 min to 2.5 h
         2 + pg_temp.seed_int('ack' || o.key, 44) AS minutes_to_ack,           -- 2 to 45 min
         pg_temp.seed_int('hand' || o.key, 25) = 0 AS cleared_by_hand,         -- 1 in 25
         (1 + pg_temp.seed_int('over' || o.key, 4)) / 100.0 AS overshoot,      -- 1 to 4 % of the range
         pg_temp.seed_int('who' || o.key, 7) AS who
  FROM occurrences o
),
valued AS (
  SELECT t.*, r.name AS rule, r.condition, r.threshold, r.severity, r.tag_id, r.tag_name, r.unit, r.asset_id,
         (t.raised_local AT TIME ZONE p.tz) AT TIME ZONE 'UTC' AS raised_at,
         -- Past the threshold by the overshoot.
         CASE r.condition
           WHEN 'ABOVE' THEN r.threshold + r.span * t.overshoot
           WHEN 'BELOW' THEN r.threshold - r.span * t.overshoot
           ELSE r.threshold
         END AS trigger_value,
         -- Back past the deadband (a digital signal back to 0).
         CASE r.condition
           WHEN 'ABOVE' THEN r.threshold - r.deadband - r.span * 0.05
           WHEN 'BELOW' THEN r.threshold + r.deadband + r.span * 0.05
           WHEN 'EQUAL' THEN 1 - r.threshold
           ELSE r.threshold
         END AS clear_value
  FROM timed t
  JOIN rules r ON r.id = t.definition_id
  CROSS JOIN params p
)
SELECT
  pg_temp.seed_uuid(v.key) AS id,
  v.definition_id, v.rule, v.tag_id, v.asset_id, v.severity, v.tag_name, v.unit,
  v.rule || ': ' || v.tag_name || ' '
    || CASE v.condition WHEN 'ABOVE' THEN 'above' WHEN 'BELOW' THEN 'below' WHEN 'EQUAL' THEN 'equal to' ELSE 'not equal to' END
    || ' ' || pg_temp.reading(v.threshold, v.unit) || ' (' || pg_temp.reading(v.trigger_value, v.unit) || ')' AS message,
  v.trigger_value,
  -- Cleared by hand: no reading cleared it.
  CASE WHEN v.cleared_by_hand THEN NULL ELSE v.clear_value END AS clear_value,
  v.raised_at,
  v.raised_at + make_interval(mins => v.minutes_active) AS cleared_at,
  v.raised_at + make_interval(mins => v.minutes_to_ack) AS acknowledged_at,
  v.minutes_to_ack <= v.minutes_active AS acknowledged_first,
  v.cleared_by_hand,
  -- Mostly the three operators, sometimes the supervisor.
  (SELECT id FROM users WHERE email = (ARRAY[
     'liam.carter@example.com', 'sofia.reyes@example.com', 'noah.bennett@example.com',
     'liam.carter@example.com', 'sofia.reyes@example.com', 'noah.bennett@example.com',
     'ava.mitchell@example.com'])[1 + v.who]) AS acknowledged_by_id,
  (ARRAY['Crew dispatched', 'Known issue, monitoring', 'Reset locally', 'Checked on site', NULL, NULL, NULL, NULL])
    [1 + pg_temp.seed_int('note' || v.key, 8)] AS acknowledge_note,
  -- Only admins clear by hand.
  CASE WHEN v.cleared_by_hand
       THEN (SELECT id FROM users WHERE email = (ARRAY['ava.mitchell@example.com', 'noah.bennett@example.com'])[1 + v.who % 2])
  END AS cleared_by_id
FROM valued v;

INSERT INTO alarms (
  id, definition_id, tag_id, asset_id, severity, state, message, trigger_value, clear_value,
  raised_at, cleared_at, acknowledged_at, acknowledged_by_id, acknowledge_note, updated_at
)
SELECT id, definition_id, tag_id, asset_id, severity, 'CLOSED', message, trigger_value, clear_value,
       raised_at, cleared_at, acknowledged_at, acknowledged_by_id, acknowledge_note, now()
FROM alarms_2025
ON CONFLICT (id) DO NOTHING;

-- ─── 2025: the readings agree with the alarms ───────────────────────────────
-- 003's 2025 readings stay in the normal band. While an alarm is active its
-- tag reads the trigger value, and there is a reading at the very minute it
-- was raised and (unless an admin cleared it by hand) cleared, as the
-- evaluator saw them. Where a 15-minute reading already falls on that
-- minute, DO NOTHING keeps it: the UPDATE has set it to the trigger value at
-- a raise, and at a clear it is a normal reading. As above, readings already
-- on the trigger value are skipped, so a re-run rewrites nothing.

UPDATE measurements m
SET value = a.trigger_value
FROM alarms_2025 a
WHERE m.tag_id = a.tag_id
  AND m.ts >= a.raised_at AT TIME ZONE 'UTC'
  AND m.ts < a.cleared_at AT TIME ZONE 'UTC'
  AND m.value <> a.trigger_value;

INSERT INTO measurements (tag_id, ts, value, quality)
SELECT tag_id, raised_at AT TIME ZONE 'UTC', trigger_value, 'GOOD'::"MeasurementQuality"
FROM alarms_2025
UNION ALL
SELECT tag_id, cleared_at AT TIME ZONE 'UTC', clear_value, 'GOOD'::"MeasurementQuality"
FROM alarms_2025
WHERE NOT cleared_by_hand
ON CONFLICT (tag_id, ts) DO NOTHING;

-- ─── 2025: each alarm's timeline in the logbook ─────────────────────────────

INSERT INTO logbook_entries (id, category, severity, title, body, occurred_at, asset_id, alarm_id, author_id, updated_at)
SELECT pg_temp.seed_uuid('log-raised-' || a.id), 'ALARM',
       (CASE a.severity WHEN 'CRITICAL' THEN 'CRITICAL' WHEN 'HIGH' THEN 'CRITICAL'
                        WHEN 'MEDIUM' THEN 'WARNING' WHEN 'LOW' THEN 'WARNING' ELSE 'INFO' END)::"LogSeverity",
       'Alarm raised: ' || a.rule, a.message, a.raised_at, a.asset_id, a.id, NULL, now()
FROM alarms_2025 a
ON CONFLICT (id) DO NOTHING;

INSERT INTO logbook_entries (id, category, severity, title, body, occurred_at, asset_id, alarm_id, author_id, updated_at)
SELECT pg_temp.seed_uuid('log-ack-' || a.id), 'ALARM', 'INFO',
       'Alarm acknowledged: ' || a.rule,
       'Acknowledged by ' || u.name || coalesce(': ' || a.acknowledge_note, '.'),
       a.acknowledged_at, a.asset_id, a.id, NULL, now()
FROM alarms_2025 a
JOIN users u ON u.id = a.acknowledged_by_id
ON CONFLICT (id) DO NOTHING;

-- Cleared by a reading back past the deadband…
INSERT INTO logbook_entries (id, category, severity, title, body, occurred_at, asset_id, alarm_id, author_id, updated_at)
SELECT pg_temp.seed_uuid('log-cleared-' || a.id), 'ALARM', 'INFO',
       'Alarm cleared: ' || a.rule,
       a.tag_name || ' back to ' || pg_temp.reading(a.clear_value, a.unit) || '.',
       a.cleared_at, a.asset_id, a.id, NULL, now()
FROM alarms_2025 a
WHERE NOT a.cleared_by_hand
ON CONFLICT (id) DO NOTHING;

-- …or by an admin.
INSERT INTO logbook_entries (id, category, severity, title, body, occurred_at, asset_id, alarm_id, author_id, updated_at)
SELECT pg_temp.seed_uuid('log-cleared-' || a.id), 'ALARM', 'INFO',
       'Alarm cleared manually: ' || a.rule,
       'Cleared by ' || u.name || '.',
       a.cleared_at, a.asset_id, a.id, NULL, now()
FROM alarms_2025 a
JOIN users u ON u.id = a.cleared_by_id
WHERE a.cleared_by_hand
ON CONFLICT (id) DO NOTHING;

-- ─── 2025: the audit records of those acknowledgements and clears ───────────
-- Acknowledged before the clear: ACTIVE → ACKNOWLEDGED, then the clear closes
-- it. Acknowledged after: the clear makes it CLEARED, the acknowledgement CLOSED.

INSERT INTO audit_logs (id, actor_id, action, entity_type, entity_id, summary, changes, created_at)
SELECT pg_temp.seed_uuid('audit-ack-' || a.id), a.acknowledged_by_id, 'alarm.acknowledge', 'ALARM', a.id,
       'Acknowledged “' || a.message || '”',
       jsonb_build_object('state', CASE WHEN a.acknowledged_first
                                        THEN jsonb_build_object('from', 'ACTIVE', 'to', 'ACKNOWLEDGED')
                                        ELSE jsonb_build_object('from', 'CLEARED', 'to', 'CLOSED') END)
         || CASE WHEN a.acknowledge_note IS NULL THEN '{}'::jsonb ELSE jsonb_build_object('note', a.acknowledge_note) END,
       a.acknowledged_at
FROM alarms_2025 a
WHERE a.acknowledged_by_id IS NOT NULL
ON CONFLICT (id) DO NOTHING;

INSERT INTO audit_logs (id, actor_id, action, entity_type, entity_id, summary, changes, created_at)
SELECT pg_temp.seed_uuid('audit-clear-' || a.id), a.cleared_by_id, 'alarm.clear', 'ALARM', a.id,
       'Cleared “' || a.message || '” by hand',
       jsonb_build_object('state', CASE WHEN a.acknowledged_first
                                        THEN jsonb_build_object('from', 'ACKNOWLEDGED', 'to', 'CLOSED')
                                        ELSE jsonb_build_object('from', 'ACTIVE', 'to', 'CLEARED') END),
       a.cleared_at
FROM alarms_2025 a
WHERE a.cleared_by_hand AND a.cleared_by_id IS NOT NULL
ON CONFLICT (id) DO NOTHING;

-- ─── 2025: morning handovers ────────────────────────────────────────────────
-- Every morning the night operator hands over, with the night's alarm count.
-- Who worked the night follows the shift plan's weekly rotation above.

WITH params AS (
  SELECT COALESCE(NULLIF(current_setting('app.shift_time_zone', true), ''), 'Europe/Budapest') AS tz
),
crew AS (
  SELECT id, row_number() OVER (ORDER BY email) - 1 AS k
  FROM users
  WHERE email IN ('liam.carter@example.com', 'sofia.reyes@example.com', 'noah.bennett@example.com')
),
-- The night shift that ends on `day`: 22:00 the evening before to 06:00,
-- plant time, stored as UTC.
nights AS (
  SELECT d::date AS day,
         ((d::date - 1 + TIME '22:00') AT TIME ZONE p.tz) AT TIME ZONE 'UTC' AS starts_at,
         ((d::date + TIME '06:00') AT TIME ZONE p.tz) AT TIME ZONE 'UTC' AS ends_at
  FROM params p, generate_series(DATE '2025-01-01', DATE '2025-12-31', INTERVAL '1 day') AS d
),
counted AS (
  SELECT n.*,
         (SELECT count(*) FROM alarms_2025 a WHERE a.raised_at >= n.starts_at AND a.raised_at < n.ends_at) AS alarm_count
  FROM nights n
)
INSERT INTO logbook_entries (id, category, severity, title, body, occurred_at, asset_id, author_id, updated_at)
SELECT pg_temp.seed_uuid('handover-' || n.day), 'SHIFT', 'INFO', 'Handover: night to morning',
       CASE n.alarm_count WHEN 0 THEN 'Quiet night, no alarms.'
                          WHEN 1 THEN 'One alarm overnight.'
                          ELSE n.alarm_count || ' alarms overnight.' END
         || ' ' || (ARRAY['Pumps on auto, no open work orders.', 'Reservoir refilled overnight.',
                          'Chlorine analyser flushed at 04:30.', 'Pump 2 on standby.',
                          'Security patrol passed PS-01 at 02:00.', 'Nothing else to report.'])
                   [1 + pg_temp.seed_int('handover-' || n.day, 6)],
       n.ends_at + make_interval(mins => 5 + pg_temp.seed_int('handover-at-' || n.day, 15)),
       NULL, c.id, now()
FROM counted n
-- The night slot of the plan's rotation, in the week the night started.
JOIN crew c ON c.k = (2 + extract(week FROM n.day - 1)::int) % 3
ON CONFLICT (id) DO NOTHING;

-- ─── 2025: what people wrote ────────────────────────────────────────────────
-- Times are plant time. They tell the year the alarm counts above show.

WITH params AS (
  SELECT COALESCE(NULLIF(current_setting('app.shift_time_zone', true), ''), 'Europe/Budapest') AS tz
)
INSERT INTO logbook_entries (id, category, severity, title, body, occurred_at, asset_id, author_id, updated_at)
SELECT pg_temp.seed_uuid('note-2025-' || v.k), v.category::"LogbookCategory", v.severity::"LogSeverity", v.title, v.body,
       (v.local_time::timestamp AT TIME ZONE p.tz) AT TIME ZONE 'UTC', v.asset_id::uuid,
       (SELECT id FROM users WHERE email = v.email), now()
FROM params p, (VALUES
  (1, '2025-01-09 10:15', 'MAINTENANCE', 'INFO', 'Annual pump hall inspection',
   'Both pumps checked: bearings, seals and couplings OK. Next inspection January 2026.',
   '10000000-0000-4000-8000-000000000009', 'noah.bennett@example.com'),
  (2, '2025-01-21 16:40', 'NOTE', 'WARNING', 'Gale warning for tonight',
   'Gusts up to 28 m/s expected. Wind alarms likely at the weather station; PS-02 crew on standby for the surge.',
   '10000000-0000-4000-8000-000000000007', 'ava.mitchell@example.com'),
  (3, '2025-01-29 08:30', 'MAINTENANCE', 'INFO', 'Snow cleared off the solar panel',
   'Weather station went dark overnight with a flat battery. Panel brushed off, charging again, station back online.',
   '10000000-0000-4000-8000-000000000017', 'liam.carter@example.com'),
  (4, '2025-02-11 07:50', 'NOTE', 'WARNING', 'Pump 1 drive tripping at start-up',
   'Tripping every few days, always at start-up. Reset locally each time; Pump 2 takes the duty meanwhile.',
   '10000000-0000-4000-8000-000000000010', 'liam.carter@example.com'),
  (5, '2025-02-14 11:00', 'MAINTENANCE', 'INFO', 'Pump 1 drive inspected',
   'Undervoltage at start in the drive log, nothing else. Vendor contacted.',
   '10000000-0000-4000-8000-000000000010', 'noah.bennett@example.com'),
  (6, '2025-02-26 13:20', 'NOTE', 'INFO', 'Expansion joint gap high in the cold',
   'Gap above 110 mm on frosty mornings, as every winter. Structural engineer informed; no action needed.',
   '10000000-0000-4000-8000-000000000018', 'sofia.reyes@example.com'),
  (7, '2025-03-12 09:45', 'NOTE', 'WARNING', 'River rising with the snowmelt',
   'River above 5 m at the bridge. Flood watch until the weekend; intake screens at PS-01 checked twice a day.',
   '10000000-0000-4000-8000-000000000019', 'ava.mitchell@example.com'),
  (8, '2025-03-19 15:10', 'MAINTENANCE', 'WARNING', 'Pump 1 drive control board failing',
   'Vendor confirmed a failing control board. Replacement ordered; Pump 1 runs only when Pump 2 cannot cope.',
   '10000000-0000-4000-8000-000000000010', 'noah.bennett@example.com'),
  (9, '2025-04-01 14:30', 'MAINTENANCE', 'INFO', 'Pump 1 drive control board replaced',
   'New board fitted, parameters restored from the backup. Test run OK, Pump 1 back on duty.',
   '10000000-0000-4000-8000-000000000010', 'noah.bennett@example.com'),
  (10, '2025-04-03 10:00', 'MAINTENANCE', 'INFO', 'Reservoir level transmitter calibrated',
   'Two-point check against the staff gauge, within 1 cm.',
   '10000000-0000-4000-8000-000000000004', 'noah.bennett@example.com'),
  (11, '2025-04-16 18:20', 'NOTE', 'WARNING', 'Turbidity up after every shower',
   'Turbidity alarms after each heavy shower this month. Lab samples taken; the treatment works raised the coagulant dose.',
   '10000000-0000-4000-8000-000000000005', 'sofia.reyes@example.com'),
  (12, '2025-05-07 09:00', 'MAINTENANCE', 'INFO', 'Sample pump strainer cleaned',
   'Sample flow back to 4 L/min.',
   '10000000-0000-4000-8000-000000000015', 'liam.carter@example.com'),
  (13, '2025-05-22 13:45', 'NOTE', 'INFO', 'Summer operating mode from 1 June',
   'Reservoir kept above 5 m during the day to cover peak demand.',
   '10000000-0000-4000-8000-000000000004', 'ava.mitchell@example.com'),
  (14, '2025-05-30 08:10', 'NOTE', 'INFO', 'Water temperature alarm on for the summer',
   'Water temperature high (25 °C) is enabled until the end of August.',
   '10000000-0000-4000-8000-000000000005', 'ava.mitchell@example.com'),
  (15, '2025-06-24 14:00', 'NOTE', 'WARNING', 'Heatwave: demand up',
   'Consumption 30 % above normal. Expect low reservoir and low suction pressure alarms; both pumps on duty in the afternoons.',
   NULL, 'ava.mitchell@example.com'),
  (16, '2025-07-09 12:30', 'NOTE', 'CRITICAL', 'Reservoir below 1 m',
   'Reservoir low level alarm again this afternoon. Hosepipe ban requested from the municipality; both pumps running.',
   '10000000-0000-4000-8000-000000000004', 'sofia.reyes@example.com'),
  (17, '2025-07-15 10:20', 'NOTE', 'WARNING', 'Chlorine residual dropping in warm water',
   'Low residual alarms every few days since the water warmed up. Dosing set point raised from 0.7 to 0.8 mg/L.',
   '10000000-0000-4000-8000-000000000005', 'liam.carter@example.com'),
  (18, '2025-07-30 07:40', 'MAINTENANCE', 'INFO', 'PS-01 door contact replaced',
   'The contact was loose and caused most of this month''s intrusion alarms.',
   '10000000-0000-4000-8000-000000000003', 'noah.bennett@example.com'),
  (19, '2025-08-12 11:15', 'MAINTENANCE', 'INFO', 'Tank 1 level sensor cleaned',
   'Condensation on the radar lens. Cleaned; reading matches the sight glass.',
   '10000000-0000-4000-8000-000000000013', 'noah.bennett@example.com'),
  (20, '2025-08-28 09:30', 'NOTE', 'INFO', 'Heatwave over',
   'Demand back to normal; reservoir day target back to 4 m. Hosepipe ban lifted.',
   NULL, 'ava.mitchell@example.com'),
  (21, '2025-09-09 06:50', 'NOTE', 'WARNING', 'Dosing pump stopping on fault',
   'Stopped again overnight; restarted locally. Residual still within limits.',
   '10000000-0000-4000-8000-000000000014', 'sofia.reyes@example.com'),
  (22, '2025-09-17 13:00', 'MAINTENANCE', 'WARNING', 'Dosing pump diaphragm cracked',
   'Spare diaphragm fitted as a stopgap; new pump ordered.',
   '10000000-0000-4000-8000-000000000014', 'noah.bennett@example.com'),
  (23, '2025-10-01 10:40', 'MAINTENANCE', 'INFO', 'Chlorine dosing pump replaced',
   'New DoseMaster 20 installed and calibrated at 6 L/h.',
   '10000000-0000-4000-8000-000000000014', 'noah.bennett@example.com'),
  (24, '2025-10-08 15:30', 'NOTE', 'WARNING', 'Autumn rains: inflow to PS-02 rising',
   'Wet well high level alarms every other day since the rains started. Lift pump on auto; overflow screens cleaned.',
   '10000000-0000-4000-8000-000000000006', 'liam.carter@example.com'),
  (25, '2025-10-14 10:00', 'MAINTENANCE', 'INFO', 'Reservoir level transmitter calibrated',
   'Two-point check against the staff gauge, within 1 cm.',
   '10000000-0000-4000-8000-000000000004', 'noah.bennett@example.com'),
  (26, '2025-10-21 09:00', 'MAINTENANCE', 'INFO', 'Sample line flushed',
   'Leaves and silt in the sample line after the storms. Flushed; sample flow normal.',
   '10000000-0000-4000-8000-000000000015', 'sofia.reyes@example.com'),
  (27, '2025-11-04 17:20', 'NOTE', 'CRITICAL', 'Storm surge warning',
   'Sea level forecast 3.8 m at high tide tonight. Harbour quay closed; PS-02 manned overnight.',
   '10000000-0000-4000-8000-000000000016', 'ava.mitchell@example.com'),
  (28, '2025-11-05 07:10', 'NOTE', 'INFO', 'Storm night over',
   'Surge peaked at 3.75 m at 23:40. No overflow at PS-02; quay reopened at 06:30.',
   '10000000-0000-4000-8000-000000000006', 'noah.bennett@example.com'),
  (29, '2025-11-14 08:50', 'NOTE', 'WARNING', 'River flood watch',
   'River above 5.2 m after a week of rain. Bridge monitoring unit not reporting since last night; field visit once the water drops.',
   '10000000-0000-4000-8000-000000000008', 'ava.mitchell@example.com'),
  (30, '2025-11-27 14:00', 'MAINTENANCE', 'INFO', 'Bridge pier inspection',
   'Divers checked the piers for scour after the flood: no damage.',
   '10000000-0000-4000-8000-000000000008', 'noah.bennett@example.com'),
  (31, '2025-12-03 09:15', 'MAINTENANCE', 'INFO', 'Weather station battery replaced',
   'The old battery no longer lasted the night. New 100 Ah battery fitted.',
   '10000000-0000-4000-8000-000000000017', 'liam.carter@example.com'),
  (32, '2025-12-22 16:00', 'NOTE', 'INFO', 'Holiday cover',
   'Reduced staffing from 24 December to 1 January. On-call rota on the notice board; call the supervisor for anything that needs a crew.',
   NULL, 'ava.mitchell@example.com')
) AS v(k, local_time, category, severity, title, body, asset_id, email)
ON CONFLICT (id) DO NOTHING;

-- ─── 2025: device status changes ────────────────────────────────────────────
-- In the logbook as the app records them (a system event, no author). A
-- person's change also has its audit record; "reporting again" is automatic.

CREATE TEMP TABLE device_changes_2025 ON COMMIT DROP AS
WITH params AS (
  SELECT COALESCE(NULLIF(current_setting('app.shift_time_zone', true), ''), 'Europe/Budapest') AS tz
)
SELECT v.k,
       (v.local_time::timestamp AT TIME ZONE p.tz) AT TIME ZONE 'UTC' AS changed_at,
       d.id AS device_id, d.name, d.serial_number, d.asset_id, v.from_status, v.to_status,
       u.id AS actor_id, u.name AS actor_name
FROM params p, (VALUES
  (1,  '2025-01-28 22:15', '20000000-0000-4000-8000-000000000008', 'ONLINE', 'OFFLINE', 'sofia.reyes@example.com'),  -- Weather logger, battery flat
  (2,  '2025-01-29 08:25', '20000000-0000-4000-8000-000000000008', 'OFFLINE', 'ONLINE', NULL),                       -- reporting again
  (3,  '2025-04-01 09:00', '20000000-0000-4000-8000-000000000002', 'ONLINE', 'MAINTENANCE', 'noah.bennett@example.com'), -- Pump 1 drive, new board
  (4,  '2025-04-01 14:20', '20000000-0000-4000-8000-000000000002', 'MAINTENANCE', 'ONLINE', 'noah.bennett@example.com'),
  (5,  '2025-08-12 10:30', '20000000-0000-4000-8000-000000000010', 'ONLINE', 'MAINTENANCE', 'noah.bennett@example.com'), -- Tank 1 level sensor, cleaning
  (6,  '2025-08-12 11:10', '20000000-0000-4000-8000-000000000010', 'MAINTENANCE', 'ONLINE', 'noah.bennett@example.com'),
  (7,  '2025-10-01 09:30', '20000000-0000-4000-8000-000000000011', 'ONLINE', 'MAINTENANCE', 'noah.bennett@example.com'), -- Dosing pump controller, new pump
  (8,  '2025-10-01 10:35', '20000000-0000-4000-8000-000000000011', 'MAINTENANCE', 'ONLINE', 'noah.bennett@example.com'),
  (9,  '2025-11-14 08:30', '20000000-0000-4000-8000-000000000009', 'ONLINE', 'OFFLINE', 'noah.bennett@example.com'),     -- Bridge monitoring unit, flood
  (10, '2025-11-20 13:05', '20000000-0000-4000-8000-000000000009', 'OFFLINE', 'ONLINE', NULL)                            -- reporting again
) AS v(k, local_time, device_id, from_status, to_status, email)
JOIN devices d ON d.id = v.device_id::uuid
LEFT JOIN users u ON u.email = v.email;

INSERT INTO logbook_entries (id, category, severity, title, body, occurred_at, asset_id, author_id, updated_at)
SELECT pg_temp.seed_uuid('device-2025-' || c.k), 'DEVICE',
       (CASE c.to_status WHEN 'OFFLINE' THEN 'WARNING' WHEN 'FAULT' THEN 'CRITICAL' ELSE 'INFO' END)::"LogSeverity",
       c.name || ' is ' || lower(c.to_status),
       'Status changed from ' || lower(c.from_status) || ' to ' || lower(c.to_status) || coalesce(' by ' || c.actor_name, '') || '.',
       c.changed_at, c.asset_id, NULL, now()
FROM device_changes_2025 c
ON CONFLICT (id) DO NOTHING;

INSERT INTO audit_logs (id, actor_id, action, entity_type, entity_id, summary, changes, created_at)
SELECT pg_temp.seed_uuid('audit-device-2025-' || c.k), c.actor_id, 'device.update', 'DEVICE', c.device_id,
       'Updated device ' || c.name || ' (' || c.serial_number || ')',
       jsonb_build_object('status', jsonb_build_object('from', c.from_status, 'to', c.to_status)),
       c.changed_at
FROM device_changes_2025 c
WHERE c.actor_id IS NOT NULL
ON CONFLICT (id) DO NOTHING;

-- Only ONLINE devices report, so their tags have no readings from a change
-- away from ONLINE until the device's next change (the next row of the list).
DELETE FROM measurements m
USING device_changes_2025 went, device_changes_2025 back, tags t
WHERE went.to_status <> 'ONLINE'
  AND back.k = went.k + 1
  AND back.device_id = went.device_id
  AND t.device_id = went.device_id
  AND m.tag_id = t.id
  AND m.ts >= went.changed_at AT TIME ZONE 'UTC'
  AND m.ts < back.changed_at AT TIME ZONE 'UTC';

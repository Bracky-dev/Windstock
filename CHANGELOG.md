# Windstock server changelog

Versions go 1.00, 1.01, 1.02 … (one step per server code change), kept in `VERSION`; each release is tagged `server-v<version>`.

## 1.01 — 2026-12-22

- Privacy: server logs no longer hold exact player positions. They are rounded to
  a ~100 mile grid (`logsafe.py`), map tile numbers are left out, and coordinates
  in logged web addresses are blanked. Gameplay is unchanged.

## 1.00 — 2026-12-11

First versioned release: the 0.35 public server as running on windstock.org.

- "Pogo in 2016" values: 2016 catch formula and throw XP, hatch XP by km, 2016 gym
  training/prestige, max 10 defenders, incense/lure timings, daily bonuses,
  speed limits 25/25/6.5 mph, max level 40.
- SQLite world packs, research reward encounters, Discord-linked website logins,
  tutorial + starter catch for new trainers.
- Console hides online/tunnel/website lines (still in server-log.txt).
- Version shown in the start banner and the "listening" log line.

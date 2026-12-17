#!/usr/bin/env python3
# Run: python3 tests/opencode-prune.test.py
import argparse
import io
import os
import sqlite3
import sys
import tempfile
import unittest
from contextlib import closing, redirect_stderr, redirect_stdout
from datetime import datetime, timedelta
from importlib.machinery import SourceFileLoader
from importlib.util import module_from_spec, spec_from_loader
from pathlib import Path
from unittest import mock

SCRIPT = Path(__file__).resolve().parent.parent / "opencode" / "bin" / "opencode-prune"
_loader = SourceFileLoader("opencode_prune", str(SCRIPT))
mod = module_from_spec(spec_from_loader("opencode_prune", _loader))
_loader.exec_module(mod)

SCHEMA = """
CREATE TABLE project (id TEXT PRIMARY KEY, worktree TEXT NOT NULL);
CREATE TABLE session_v2 (id TEXT PRIMARY KEY, project_id TEXT NOT NULL, parent_id TEXT, title TEXT, time_updated INTEGER NOT NULL);
CREATE TABLE session_message (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, data TEXT NOT NULL);
CREATE TABLE session_part (id TEXT PRIMARY KEY, session_id TEXT NOT NULL, data TEXT NOT NULL);
CREATE TABLE event (id TEXT PRIMARY KEY, aggregate_id TEXT NOT NULL, data TEXT NOT NULL);
CREATE TABLE kv (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE session (id TEXT PRIMARY KEY);
CREATE TABLE message (id TEXT PRIMARY KEY, session_id TEXT);
CREATE TABLE part (id TEXT PRIMARY KEY, session_id TEXT, data TEXT);
CREATE TABLE todo (session_id TEXT);
CREATE TABLE session_share (session_id TEXT);
"""

SESSIONS = [
    ("g", None, "pg", "global", 50),
    ("a", None, "p1", "alt a", 40),
    ("a1", "a", "p1", "sub", 40),
    ("a2", "a", "p1", "sub", 40),
    ("b", None, "missing", None, 35),
    ("c", None, "p2", "neu", 5),
    ("c1", "c", "p2", "sub", 40),
]

FAKE_OPENCODE = """#!/bin/bash
echo "$*" >> "$FAKE_LOG"
if [ "$1 $2 $3" = "api get /api/session/active" ]; then
  [ "$FAKE_ACTIVE" = fail ] && exit 1
  if [ -n "$FAKE_ACTIVE_LATER" ] && [ -e "$FAKE_LOG.active" ]; then
    printf '%s' "$FAKE_ACTIVE_LATER"
    exit 0
  fi
  touch "$FAKE_LOG.active"
  printf '%s' "$FAKE_ACTIVE"
  exit 0
fi
if [ "$1 $2" = "api delete" ]; then
  id="${3#/api/session/}"
  for f in $FAKE_FAIL; do [ "$f" = "$id" ] && exit 1; done
  [ -n "$FAKE_DB" ] && sqlite3 "$FAKE_DB" "DELETE FROM session_v2 WHERE id='$id' OR parent_id='$id'"
  exit 0
fi
exit 2
"""

EOF = object()


def noon_ms(days_ago):
    day = datetime.now().replace(hour=12, minute=0, second=0, microsecond=0) - timedelta(days=days_ago)
    return int(day.timestamp() * 1000)


def cutoff_ms(days):
    return int((datetime.now() - timedelta(days=days)).timestamp() * 1000)


def make_db(path):
    with closing(sqlite3.connect(path)) as conn:
        conn.execute("PRAGMA journal_mode=WAL")
        conn.executescript(SCHEMA)
        conn.executemany(
            "INSERT INTO project VALUES (?, ?)",
            [("p1", "/Users/x/merlin-spricht"), ("p2", "/Users/x/dotfiles"), ("pg", "/")],
        )
        for id, parent, project, title, days in SESSIONS:
            conn.execute(
                "INSERT INTO session_v2 VALUES (?, ?, ?, ?, ?)", (id, project, parent, title, noon_ms(days))
            )
            conn.execute("INSERT INTO session_message VALUES (?, ?, ?)", (f"m-{id}", id, "x" * 100))
            conn.execute("INSERT INTO event VALUES (?, ?, ?)", (f"e-{id}", id, "x" * 100))
        conn.commit()


def touch(db, id, days_ago):
    with closing(sqlite3.connect(db)) as conn:
        conn.execute("UPDATE session_v2 SET time_updated = ? WHERE id = ?", (noon_ms(days_ago), id))
        conn.commit()


def count(db, table):
    with closing(sqlite3.connect(db)) as conn:
        return conn.execute(f"SELECT count(*) FROM {table}").fetchone()[0]


def ids(db):
    with closing(sqlite3.connect(db)) as conn:
        return [row[0] for row in conn.execute("SELECT id FROM session_v2")]


def seed_v1(db, v1_ids, migration, parts=0, part_bytes=0):
    with closing(sqlite3.connect(db)) as conn:
        for id in v1_ids:
            conn.execute("INSERT INTO session VALUES (?)", (id,))
            conn.execute("INSERT INTO message VALUES (?, ?)", (f"msg-{id}", id))
            conn.execute("INSERT INTO todo VALUES (?)", (id,))
            conn.execute("INSERT INTO session_share VALUES (?)", (id,))
        for i in range(parts):
            conn.execute("INSERT INTO part VALUES (?, ?, ?)", (f"part-{i}", v1_ids[0], "x" * part_bytes))
        if migration is not None:
            conn.execute("INSERT INTO kv VALUES ('migration.v1-v2', ?)", (migration,))
        conn.commit()


def read_log():
    path = Path(os.environ["FAKE_LOG"])
    return path.read_text() if path.exists() else ""


class FakeStdin:
    def __init__(self, tty, answer):
        self.tty = tty
        self.answer = answer

    def isatty(self):
        return self.tty

    def readline(self):
        return "" if self.answer is EOF else self.answer + "\n"


def run_main(argv=None, tty=True, answer="j"):
    out = io.StringIO()
    with mock.patch.object(sys, "stdin", FakeStdin(tty, answer)), redirect_stdout(out), redirect_stderr(io.StringIO()):
        code = mod.main(argv if argv is not None else ["--older-than", "30d"])
    return code, out.getvalue()


EXAMPLE = """\
Sessions, die seit mehr als 30 Tagen nicht geändert wurden: 1.772 von 2.075
(dazu 9.012 Subagent-Sessions)
  merlin-spricht       800
  merlin-dashboard     231
  dotfiles             228
  ohne Projekt         155
  weitere Projekte     358
  älteste:  2025-08-27  Assisting with coding tasks and questions
  jüngste:  2026-11-13  Gmail-MCP-Verbindung herstellen

Altdaten aus OpenCode 1 (4.530 Sessions) werden geleert.
Datenbank: jetzt 14,5 GB, danach ca. 1,4 GB. Frei auf der Platte: 4,3 GB.
"""


def example_roots():
    middle = int(datetime(2026, 1, 1, 12).timestamp() * 1000)
    counts = [
        ("merlin-spricht", 800),
        ("merlin-dashboard", 231),
        ("dotfiles", 228),
        ("ohne Projekt", 155),
        ("ris-mvp", 120),
        ("pr-dashboard", 119),
        ("cooking", 119),
    ]
    roots = [
        mod.Root(f"{project}-{i}", "t", project, middle) for project, n in counts for i in range(n)
    ]
    roots[0] = mod.Root("first", "Assisting with coding tasks and questions", "merlin-spricht",
                        int(datetime(2025, 8, 27, 12).timestamp() * 1000))
    roots[-1] = mod.Root("last", "Gmail-MCP-Verbindung herstellen", "cooking",
                         int(datetime(2026, 11, 13, 12).timestamp() * 1000))
    return roots


class OpencodePruneTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.dir = Path(tmp.name)
        self.db = self.dir / "opencode.db"
        make_db(self.db)
        fake = self.dir / "bin" / "opencode"
        fake.parent.mkdir()
        fake.write_text(FAKE_OPENCODE)
        fake.chmod(0o755)
        env = mock.patch.dict(os.environ, {
            "FAKE_LOG": str(self.dir / "log"),
            "FAKE_ACTIVE": '{"data":{}}',
            "FAKE_ACTIVE_LATER": "",
            "FAKE_FAIL": "",
            "FAKE_DB": "",
            "PATH": f"{fake.parent}:{os.environ['PATH']}",
        })
        env.start()
        self.addCleanup(env.stop)
        self.patch(mod, "DB_PATH", self.db)
        self.patch(mod, "free_bytes", lambda path: 10**12)
        self.patch(mod, "memory_bytes", lambda: 10**12)

    def patch(self, obj, name, value):
        patcher = mock.patch.object(obj, name, value)
        patcher.start()
        self.addCleanup(patcher.stop)

    def test_parse_age(self):
        self.assertEqual(mod.parse_age("30d"), timedelta(days=30))
        self.assertEqual(mod.parse_age("2w"), timedelta(days=14))
        with self.assertRaises(argparse.ArgumentTypeError):
            mod.parse_age("12h")

    def test_plan_selects_old_roots_with_children(self):
        plan = mod.make_plan(self.db, cutoff_ms(30))
        self.assertEqual([r.id for r in plan.roots], ["g", "a", "b"])
        self.assertEqual((plan.total_roots, plan.children), (4, 2))
        self.assertEqual(plan.size_after, int(1.15 * 400))

    def test_titles_and_projects_fallback(self):
        roots = mod.make_plan(self.db, cutoff_ms(30)).roots
        self.assertEqual(
            [(r.title, r.project) for r in roots],
            [("global", "ohne Projekt"), ("alt a", "merlin-spricht"), ("(ohne Titel)", "ohne Projekt")],
        )

    def test_format_plan_matches_spec_example(self):
        plan = mod.Plan(example_roots(), total_roots=2075, children=9012, legacy_sessions=4530,
                        size_now=14_500_000_000, size_after=1_400_000_000, compact_due=False)
        self.assertEqual(mod.format_plan(plan, 30, 4_300_000_000), EXAMPLE)

    def test_no_old_sessions_prints_nothing_to_do(self):
        self.assertEqual(run_main(["--older-than", "60d"]), (0, "Nichts zu tun.\n"))
        self.assertEqual(read_log(), "")

    def test_without_terminal_only_prints_plan(self):
        code, out = run_main(tty=False)
        self.assertEqual(code, 0)
        self.assertTrue(out.startswith("Sessions, die seit mehr als 30 Tagen nicht geändert wurden: 3 von 4\n"))
        self.assertNotIn("Löschen und verkleinern?", out)
        self.assertEqual(read_log(), "")

    def test_deletes_old_roots_oldest_first(self):
        code, out = run_main()
        self.assertEqual(
            [line for line in read_log().splitlines() if "delete" in line],
            ["api delete /api/session/g", "api delete /api/session/a", "api delete /api/session/b"],
        )
        self.assertIn("Lösche Sessions … 3/3\n", out)

    def test_skips_root_used_again_after_plan(self):
        roots = mod.make_plan(self.db, cutoff_ms(30)).roots
        touch(self.db, "a", days_ago=0)
        with redirect_stdout(io.StringIO()):
            self.assertEqual(mod.delete_sessions(self.db, roots, cutoff_ms(30), set()), [])
        self.assertEqual(read_log().splitlines(), ["api delete /api/session/g", "api delete /api/session/b"])

    def test_skips_tree_with_running_session(self):
        os.environ["FAKE_ACTIVE"] = '{"data":{"a1":{"type":"running"}}}'
        code, out = run_main()
        self.assertNotIn("api delete /api/session/a\n", read_log())
        self.assertIn("  1 übersprungen, weil gerade aktiv\n", out)

    def test_failed_delete_continues_and_reports(self):
        os.environ["FAKE_FAIL"] = "g"
        code, out = run_main()
        self.assertEqual(code, 1)
        self.assertIn("api delete /api/session/b", read_log())
        self.assertIn("  1 fehlgeschlagen: g\n", out)

    def test_opencode_not_answering_deletes_nothing(self):
        os.environ["FAKE_ACTIVE"] = "fail"
        code, out = run_main()
        self.assertEqual(code, 1)
        self.assertIn("OpenCode antwortet nicht.\n", out)
        self.assertNotIn("delete", read_log())

    def test_answer_no_or_eof_deletes_nothing(self):
        self.assertEqual(run_main(answer="n")[0], 0)
        self.assertEqual(run_main(answer=EOF)[0], 0)
        self.assertNotIn("delete", read_log())
    def test_clears_v1_tables_when_migration_completed(self):
        seed_v1(self.db, ["a", "b"], '{"phase":"completed"}', parts=2)
        self.assertTrue(mod.clear_legacy(self.db))
        for table in ["session", "message", "part", "todo", "session_share"]:
            self.assertEqual(count(self.db, table), 0)
        self.assertEqual(count(self.db, "session_v2"), 7)

    def test_clears_v1_rows_of_sessions_already_deleted_in_v2(self):
        seed_v1(self.db, ["gone"], '{"phase":"completed"}')
        self.assertTrue(mod.clear_legacy(self.db))
        self.assertEqual(count(self.db, "session"), 0)

    def test_keeps_v1_tables_unless_migration_completed(self):
        seed_v1(self.db, ["a"], '{"phase":"sessions"}')
        self.assertFalse(mod.clear_legacy(self.db))
        with closing(sqlite3.connect(self.db)) as conn:
            conn.execute("DELETE FROM kv")
            conn.commit()
        self.assertFalse(mod.clear_legacy(self.db))
        self.assertEqual(count(self.db, "session"), 1)
    def seed_for_shrink(self):
        seed_v1(self.db, ["a", "b"], '{"phase":"completed"}', parts=4, part_bytes=2_000_000)
        os.environ["FAKE_DB"] = str(self.db)

    def test_full_run_shrinks_file(self):
        self.seed_for_shrink()
        before = os.path.getsize(self.db)
        code, out = run_main()
        self.assertEqual(code, 0)
        self.assertLess(os.path.getsize(self.db), before / 4)
        self.assertEqual(count(self.db, "session"), 0)
        self.assertEqual(sorted(ids(self.db)), ["c", "c1"])
        self.assertRegex(out, r"Leere Altdaten aus OpenCode 1 … fertig\n(.|\n)*Fertig: \d+,\d GB → \d+,\d GB\.\n$")

    def test_running_sessions_skip_legacy_and_shrink(self):
        self.seed_for_shrink()
        os.environ["FAKE_ACTIVE"] = '{"data":{"c":{"type":"running"},"x":{"type":"running"}}}'
        _, out = run_main()
        self.assertIn('Verkleinern übersprungen: „neu" und 1 weitere Session arbeiten gerade. '
                      "Später einfach nochmal aufrufen.\n", out)
        self.assertEqual(count(self.db, "session"), 2)

    def test_one_running_session_message(self):
        self.seed_for_shrink()
        os.environ["FAKE_ACTIVE"] = '{"data":{"c":{"type":"running"}}}'
        self.assertIn('Verkleinern übersprungen: „neu" arbeitet gerade. Später einfach nochmal aufrufen.\n',
                      run_main()[1])

    def test_too_little_disk_skips_shrink(self):
        self.seed_for_shrink()
        self.patch(mod, "free_bytes", lambda path: 0)
        code, out = run_main()
        self.assertEqual(code, 1)
        self.assertRegex(out, r"Verkleinern übersprungen: zu wenig Platz, nötig \d+,\d GB, frei 0,0 GB\.\n")

    def test_locked_database_stops_cleanly(self):
        self.seed_for_shrink()
        self.patch(mod, "BUSY_TIMEOUT_MS", 100)
        blocker = sqlite3.connect(self.db, isolation_level=None)
        self.addCleanup(blocker.close)
        blocker.execute("BEGIN IMMEDIATE")
        code, out = run_main()
        blocker.rollback()
        self.assertEqual(code, 1)
        self.assertIn("Datenbank ist gerade gesperrt, später nochmal aufrufen.\n", out)
        self.assertEqual(count(self.db, "session"), 2)

    def test_busy_checkpoint_reports_incomplete(self):
        self.seed_for_shrink()
        self.patch(mod, "BUSY_TIMEOUT_MS", 100)
        self.patch(mod, "CHECKPOINT_TRIES", 2)
        self.patch(mod, "CHECKPOINT_WAIT_S", 0)
        reader = sqlite3.connect(self.db, isolation_level=None)
        self.addCleanup(reader.close)
        reader.execute("BEGIN")
        reader.execute("SELECT count(*) FROM session_v2").fetchone()
        code, out = run_main()
        self.assertEqual(code, 1)
        self.assertIn("Datenbank nicht vollständig verkleinert, später nochmal aufrufen.\n", out)
    def test_session_started_during_deletes_skips_legacy_and_shrink(self):
        self.seed_for_shrink()
        os.environ["FAKE_ACTIVE_LATER"] = '{"data":{"c":{"type":"running"}}}'
        _, out = run_main()
        self.assertIn('Verkleinern übersprungen: „neu" arbeitet gerade. Später einfach nochmal aufrufen.\n', out)
        self.assertNotIn("Verkleinere", out)
        self.assertEqual(count(self.db, "session"), 2)
    def test_too_little_memory_skips_shrink(self):
        self.seed_for_shrink()
        self.patch(mod, "memory_bytes", lambda: 1000)
        code, out = run_main()
        self.assertEqual(code, 1)
        self.assertRegex(out, r"Verkleinern übersprungen: zu wenig Arbeitsspeicher, nötig \d+,\d GB, "
                              r"vorhanden 0,0 GB \(höchstens die Hälfte wird genutzt\)\.\n")
        self.assertNotIn("Verkleinere", out)

if __name__ == "__main__":
    unittest.main()
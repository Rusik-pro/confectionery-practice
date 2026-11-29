"""Reproducible acceptance tests using isolated SQLite databases."""
import sqlite3
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))
from warehouse import add_order, initialize, process

DAY = "2026-11-27"
FULL = [(1, 101, 20), (1, 102, 10)]


def snapshot(db):
    return tuple(db.execute(f"SELECT * FROM {table} ORDER BY rowid").fetchall()
                 for table in ("lot", "sale", "item", "pick"))


def reject(operation, expected):
    try:
        operation()
    except (ValueError, sqlite3.IntegrityError) as error:
        assert expected in str(error), (expected, str(error))
    else:
        raise AssertionError("Operation should fail")


def check(db, engine):
    before = snapshot(db)
    assert process(db, 1, DAY, engine, False)[1] == FULL
    assert before == snapshot(db)
    print(engine, "PASS preview | 101:20 102:10 | unchanged")
    for order, missing in [(2, "1 5"), (3, "2 1")]:
        reject(lambda: process(db, order, DAY, engine, True), "SHORT " + missing)
        assert snapshot(db) == before
        print(engine, "PASS shortage | order", order, "| missing", missing, "| unchanged")
    db.execute("CREATE TEMP TRIGGER interrupt_pick BEFORE INSERT ON pick "
               "WHEN NEW.lot_id=102 BEGIN SELECT RAISE(ABORT, 'test interruption'); END")
    reject(lambda: process(db, 1, DAY, engine, True), "test interruption")
    assert snapshot(db) == before
    db.execute("DROP TRIGGER interrupt_pick")
    print(engine, "PASS failure during second pick | entire shipment rolled back")
    assert process(db, 1, DAY, engine, True)[1] == FULL
    assert db.execute("SELECT boxes FROM lot ORDER BY id").fetchall() == [(0,), (15,), (12,), (8,)]
    shipped = snapshot(db)
    assert process(db, 1, DAY, engine, True)[1] == FULL and snapshot(db) == shipped
    print(engine, "PASS shipment + retry | balances 0 15 12 8")
    db.execute("INSERT INTO lot VALUES (104,1,'2026-12-20',2)")
    db.commit()
    order = add_order(db, 2, ["1=10", "1=7", "2=8"])
    expected = [(1, 102, 15), (1, 104, 2), (2, 201, 8)]
    assert process(db, order, "2026-12-20", engine, True)[1] == expected
    print(engine, "PASS exact stock + equal expiry + last day + multiple lines | 102:15 104:2 201:8")
    before = snapshot(db)
    reject(lambda: add_order(db, 1, ["1=0"]), "положительным")
    reject(lambda: add_order(db, 1, ["999=1"]), "FOREIGN KEY")
    reject(lambda: process(db, 999, DAY, engine, True), "не найден")
    assert snapshot(db) == before
    print(engine, "PASS invalid quantity, foreign key and missing order | unchanged")
    assert db.execute("PRAGMA integrity_check").fetchone() == ("ok",)
    assert not db.execute("PRAGMA foreign_key_check").fetchall()
    return snapshot(db)


def parallel_test(path):
    with closing(sqlite3.connect(path)) as db:
        initialize(db)
        add_order(db, 1, ["1=30"])
    def attempt(order):
        with closing(sqlite3.connect(path)) as db:
            db.execute("PRAGMA foreign_keys=ON")
            try:
                process(db, order, DAY, "python", True)
                return "shipped"
            except ValueError as error:
                return str(error)
    with ThreadPoolExecutor(max_workers=2) as pool:
        assert sorted(pool.map(attempt, (1, 4))) == ["SHORT 1 15", "shipped"]
    print("PASS concurrent orders | exactly one ships, other lacks 15")


if __name__ == "__main__":
    results = []
    for engine in ("python", "java"):
        with closing(sqlite3.connect(":memory:")) as db:
            db.execute("PRAGMA foreign_keys=ON")
            initialize(db)
            results.append(check(db, engine))
    assert results[0] == results[1]
    print("PASS Python/Java final database equality")
    (ROOT / "build").mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(dir=ROOT / "build") as folder:
        parallel_test(Path(folder) / "parallel.db")
    print("ALL CHECKS PASSED")
"""SQLite persistence and command-line entry point for the two FEFO engines."""
import argparse
import datetime
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
from contextlib import closing

sys.path.insert(0, str(Path(__file__).resolve().parent))
from planner import allocate

ROOT = Path(__file__).resolve().parents[1]


def initialize(db):
    sql = "\n".join((ROOT / "db" / name).read_text(encoding="utf-8")
                    for name in ("schema.sql", "seed.sql"))
    db.executescript("BEGIN IMMEDIATE;\n" + sql + "\nCOMMIT;")


def java_allocate(lines, lots, day):
    rows = [day]
    rows.extend("\t".join(map(str, ("ITEM", *line))) for line in lines)
    rows.extend("\t".join(map(str, ("LOT", *lot))) for lot in lots)
    result = subprocess.run(
        [os.environ.get("PRACTICE_JAVA", "java"), "-cp", str(ROOT / "build"), "Planner"],
        input="\n".join(rows) + "\n", text=True, capture_output=True, check=False)
    if result.returncode:
        raise ValueError(result.stderr.strip())
    return [tuple(map(int, row.split())) for row in result.stdout.splitlines()]


def process(db, order, day, engine, confirm):
    db.execute("BEGIN IMMEDIATE" if confirm else "BEGIN")
    try:
        sale = db.execute("SELECT state, shipped_on FROM sale WHERE id=?", (order,)).fetchone()
        if sale is None:
            raise ValueError("Заказ не найден")
        if sale[0] == "SHIPPED":
            picks = db.execute("SELECT product_id,lot_id,boxes FROM pick WHERE sale_id=? "
                               "ORDER BY product_id,lot_id", (order,)).fetchall()
            return "Уже отгружен " + sale[1], picks
        lines = db.execute("SELECT product_id,boxes FROM item WHERE sale_id=? "
                           "ORDER BY product_id", (order,)).fetchall()
        if not lines:
            raise ValueError("Пустой заказ")
        lots = db.execute("SELECT l.id,l.product_id,l.expiry,l.boxes FROM lot l "
                          "JOIN item i ON i.product_id=l.product_id WHERE i.sale_id=?",
                          (order,)).fetchall()
        planner = allocate if engine == "python" else java_allocate
        picks = planner(lines, lots, day)
        if confirm:
            for product, lot, count in picks:
                db.execute("UPDATE lot SET boxes=boxes-? WHERE id=?", (count, lot))
                db.execute("INSERT INTO pick VALUES (?,?,?,?)", (order, product, lot, count))
            db.execute("UPDATE sale SET state='SHIPPED', shipped_on=? WHERE id=?", (day, order))
        db.commit()
        return "Отгружен" if confirm else "План отбора", picks
    finally:
        if db.in_transaction:
            db.rollback()


def add_order(db, customer, raw_lines):
    quantities = {}
    for entry in raw_lines:
        product, boxes = map(int, entry.split("="))
        if boxes <= 0:
            raise ValueError("Количество должно быть положительным")
        quantities[product] = quantities.get(product, 0) + boxes
    with db:
        order = db.execute("INSERT INTO sale(customer_id) VALUES (?)", (customer,)).lastrowid
        db.executemany("INSERT INTO item VALUES (?,?,?)",
                       [(order, product, count) for product, count in quantities.items()])
    return order


def main():
    parser = argparse.ArgumentParser(description="Оптовые заказы кондитерских изделий")
    parser.add_argument("--db", type=Path, default=ROOT / "local" / "warehouse.db")
    parser.add_argument("--engine", choices=["python", "java"], default="python")
    commands = parser.add_subparsers(dest="cmd", required=True)
    for name in ("init", "stock", "orders"):
        commands.add_parser(name)
    receive = commands.add_parser("receive", help="Принять новую партию на склад")
    receive.add_argument("product", type=int)
    receive.add_argument("boxes", type=int)
    receive.add_argument("expiry", type=datetime.date.fromisoformat)
    create = commands.add_parser("new")
    create.add_argument("customer", type=int)
    create.add_argument("lines", nargs="+", metavar="ТОВАР=КОРОБКИ")
    for name in ("plan", "ship"):
        action = commands.add_parser(name)
        action.add_argument("order", type=int)
        action.add_argument("--date", type=datetime.date.fromisoformat, default=datetime.date.today())
    args = parser.parse_args()
    if args.cmd != "init" and not args.db.is_file():
        raise ValueError("Создайте базу командой init")
    args.db.parent.mkdir(parents=True, exist_ok=True)
    with closing(sqlite3.connect(args.db, timeout=15)) as db:
        db.execute("PRAGMA foreign_keys=ON")
        if args.cmd == "init":
            initialize(db)
            print("База готова", args.db)
        elif args.cmd == "receive":
            if args.boxes <= 0:
                raise ValueError("Количество коробок должно быть положительным")
            with db:
                lot = db.execute("INSERT INTO lot(product_id, boxes, expiry) VALUES (?,?,?)",
                                 (args.product, args.boxes, args.expiry.isoformat())).lastrowid
            print(f"Принята партия № {lot}. Коробок: {args.boxes}. Годна до {args.expiry:%d.%m.%Y}.")
        elif args.cmd == "new":
            print("Создан заказ", add_order(db, args.customer, args.lines))
        elif args.cmd in ("plan", "ship"):
            status, picks = process(db, args.order, args.date.isoformat(), args.engine, args.cmd == "ship")
            print(status, "| заказ", args.order)
            print("Товар | Партия | Коробок")
            for row in picks:
                print(*row, sep=" | ")
        else:
            if args.cmd == "stock":
                print("Товар | Название | Партия | Годен до | Коробок")
                sql = ("SELECT p.id,p.name,l.id,l.expiry,l.boxes FROM lot l "
                       "JOIN product p ON p.id=l.product_id ORDER BY p.id,l.expiry,l.id")
            else:
                print("Заказ | Покупатель | Статус | Товар | Коробок")
                sql = ("SELECT s.id,c.name,s.state,p.name,i.boxes FROM sale s JOIN customer c "
                       "ON c.id=s.customer_id JOIN item i ON i.sale_id=s.id JOIN product p "
                       "ON p.id=i.product_id ORDER BY s.id,p.id")
            for row in db.execute(sql):
                print(*row, sep=" | ")


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8")
    sys.stderr.reconfigure(encoding="utf-8")
    try:
        main()
    except (ValueError, sqlite3.Error, OSError, OverflowError) as error:
        message = str(error)
        if message.startswith("SHORT "):
            _, product, missing = message.split()
            message = f"Товар {product}: не хватает {missing} кор. Остатки сохранены."
        sys.exit(message)

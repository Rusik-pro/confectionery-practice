"""End-to-end check against a temporary warehouse. Run after compiling the server."""
from contextlib import closing
import concurrent.futures
import http.client
import json
import os
from pathlib import Path
import sqlite3
import subprocess
import sys
import tempfile
from urllib.parse import urlsplit

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "src"))
from planner import allocate

def verify(base, db):
    host = urlsplit(base)
    def request(path, payload=None, expected=200):
        conn = http.client.HTTPConnection(host.hostname, host.port, timeout=8)
        try:
            conn.request("GET" if payload is None else "POST", path,
                         None if payload is None else json.dumps(payload),
                         {"Origin": base, "Content-Type": "application/json"})
            response = conn.getresponse()
            data = response.read()
            assert response.status == expected, (response.status, data)
            return json.loads(data) if path.startswith("/api/") else data
        finally:
            conn.close()

    assert b"ordersView" in request("/") and b"engine" not in request("/")
    assert request("/style.css") and request("/app.js")
    state = request("/api/state")
    assert len(state["orders"]) == 3
    lots = [(l["id"],l["product_id"],l["expiry"],l["boxes"]) for l in state["lots"]]
    control = allocate([(1,30)],lots,state["day"])
    plan = request("/api/plan", {"order":1})
    assert plan["picks"] == list(map(list,control)) == [[1,101,20],[1,102,10]]
    assert request("/api/state") == state
    request("/api/ship", {"order":3}, 400)
    assert request("/api/state") == state
    with closing(sqlite3.connect(db)) as sql, sql:
        sql.execute("CREATE TRIGGER fail_pick BEFORE INSERT ON pick WHEN NEW.lot_id=102 BEGIN SELECT RAISE(ABORT,'interrupt'); END")
    request("/api/ship", {"order":1}, 400)
    assert request("/api/state") == state
    with closing(sqlite3.connect(db)) as sql, sql:
        assert sql.execute("SELECT count(*) FROM pick").fetchone()[0] == 0
        sql.execute("DROP TRIGGER fail_pick")
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        replies = list(pool.map(lambda _:request("/api/ship",{"order":1}),range(2)))
    assert all(r["picks"] == plan["picks"] for r in replies)
    assert sorted(r["status"].split()[0] for r in replies) == ["Отгружен","Уже"]
    lot = request("/api/receive", {"product":1,"boxes":11,"expiry":"2026-11-27"})["id"]
    order = request("/api/orders", {"customer":2,"lines":[{"product":1,"boxes":26}]})["id"]
    assert request("/api/ship", {"order":order})["picks"] == [[1,lot,11],[1,102,15]]
    print("PASS: HTTP UI, Java/Python parity, shortage, rollback, concurrent retry, receipt, order, shipment")

if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir=ROOT / "build") as tmp:
        db = Path(tmp) / "test.db"
        java = os.environ.get("PRACTICE_JAVA","java")
        server = subprocess.Popen([java,"-cp",os.pathsep.join(["build","lib/*"]),"WarehouseServer",
                                   "--no-browser","--db",str(db)],cwd=ROOT,stdout=subprocess.PIPE,text=True)
        try:
            address = server.stdout.readline().strip()
            assert address.startswith("http://127.0.0.1:"), address
            verify(address,db)
        finally:
            server.terminate()
            server.wait()

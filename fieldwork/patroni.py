"""One fresh two-node Patroni cluster and three etcd voters per incident."""

import base64
import json
import subprocess
import sys
from pathlib import Path
from time import monotonic, sleep
from urllib.request import urlopen

import psycopg2

release, fault = sys.argv[1:]
nodes = ("east", "west")
ports = {"east": 5432, "west": 5433}
stores = [2379, 3379, 4379]
host = "127.0.0.1"
ttl = 20


def launch(name, *args):
    with open(name + ".log", "a") as log:
        return subprocess.Popen(args, stdout=log, stderr=subprocess.STDOUT)


def voter(port):
    peers = ",".join(f"v{p}=http://{host}:{p + 1}" for p in stores)
    client = f"http://{host}:{port}"
    peer = f"http://{host}:{port + 1}"
    return launch(
        f"v{port}",
        "/runtime/usr/bin/etcd",
        "--name",
        f"v{port}",
        "--data-dir",
        f"/tmp/v{port}",
        "--initial-cluster",
        peers,
        "--listen-client-urls",
        client,
        "--advertise-client-urls",
        client,
        "--listen-peer-urls",
        peer,
        "--initial-advertise-peer-urls",
        peer,
    )


def patroni(node):
    api = f"{host}:{ports[node] + 2600}"
    pg = f"{host}:{ports[node]}"
    config = {
        "scope": "market",
        "name": node,
        "restapi": {"listen": api, "connect_address": api},
        "etcd3": {"hosts": [f"{host}:{p}" for p in stores]},
        "bootstrap": {
            "dcs": {
                "ttl": ttl,
                "loop_wait": 2,
                "retry_timeout": 4,
                "failsafe_mode": False,
                "postgresql": {"use_pg_rewind": True},
            },
            "initdb": ["data-checksums"],
            "pg_hba": [
                "local all all trust",
                "host all all 127.0.0.1/32 trust",
                "host replication all 127.0.0.1/32 trust",
            ],
        },
        "postgresql": {
            "listen": pg,
            "connect_address": pg,
            "data_dir": f"/tmp/{node}",
            "bin_dir": f"/usr/lib/postgresql/{release.split('.')[0]}/bin",
            "authentication": {
                "superuser": {"username": "postgres", "password": "local"},
                "replication": {"username": "replica", "password": "local"},
            },
            "parameters": {"unix_socket_directories": "/tmp", "shared_buffers": "32MB"},
        },
    }
    path = node + ".yaml"
    Path(path).write_text(json.dumps(config))
    return launch(node, sys.executable, "-m", "patroni", path)


def request(port, path, body=None):
    try:
        with urlopen(f"http://{host}:{port}/{path}", body, timeout=0.6) as response:
            return json.load(response)
    except OSError:
        return None


def healthy():
    return [p for p in stores if (request(p, "health") or {}).get("health") == "true"]


def route():
    # Require agreement between a linearizable DCS read and Patroni's writer check.
    key = base64.b64encode(b"/service/market/leader").decode()
    for port in stores:
        data = request(port, "v3/kv/range", json.dumps({"key": key}).encode())
        if data:
            break
    if not data or not data.get("kvs"):
        return None
    owner = base64.b64decode(data["kvs"][0]["value"]).decode()
    writers = [n for n in nodes if request(ports[n] + 2600, "primary")]
    if len(writers) > 1:
        raise RuntimeError("Two writer routes")
    return owner if writers == [owner] else None


def sql(node, query, user="postgres"):
    conn = psycopg2.connect(host=host, port=ports[node], dbname="postgres", user=user, connect_timeout=2)
    try:
        conn.autocommit = True
        with conn.cursor() as cur:
            cur.execute(query)
            if cur.description:
                return cur.fetchone()[0]
    finally:
        conn.close()


def wait(label, condition, limit=25):
    deadline = monotonic() + limit
    while monotonic() < deadline:
        try:
            if condition():
                return
        except (psycopg2.OperationalError, psycopg2.errors.UndefinedTable):
            pass
        sleep(0.25)
    raise RuntimeError(f"Timed out waiting for {label}")


def fenced(node):
    try:
        sql(node, "INSERT INTO sales VALUES (99,0)", "clerk")
    except psycopg2.errors.ReadOnlySqlTransaction:
        return "25006"
    except psycopg2.OperationalError:
        if (
            subprocess.run(
                ["pg_isready", "-h", host, "-p", str(ports[node])], stdout=subprocess.DEVNULL, check=False
            ).returncode
            == 2
        ):
            return "offline"
        return None
    raise RuntimeError(f"Unexpected write on {node}")


def drill():
    voters = {p: voter(p) for p in stores}
    wait("three voters", lambda: healthy() == stores)
    east = patroni("east")
    wait("initial route", lambda: route() == "east")
    assert sql("east", "SELECT split_part(current_setting('server_version'),' ',1)") == release
    sql("east", "CREATE ROLE clerk LOGIN; GRANT CREATE ON SCHEMA public TO clerk")
    sql("east", "CREATE TABLE sales(id int primary key, cents int not null)", "clerk")
    sql("east", Path("/answer.sql").read_text(), "clerk")
    assert sql("east", "SELECT record_sale(1,150)", "clerk") is True
    assert sql("east", "SELECT record_sale(1,150)", "clerk") is False, "Unsafe retry"
    patroni("west")
    wait("sale 1", lambda: sql("west", "SELECT cents FROM sales WHERE id=1") == 150)
    print(f"ready release={release} fault={fault} voters=3 writer=east replicated=1")

    start = monotonic()
    lost = []
    if fault == "leader":
        # Stop the controller first. A graceful Patroni stop would release its lease.
        east.kill()
        east.wait()
        subprocess.run(["pg_ctl", "-D", "/tmp/east", "-m", "immediate", "-w", "stop"], check=True)
        assert fenced("east") == "offline" and route() is None
        print("fenced=east probe=offline route=none")
    else:
        lost = stores[: 1 if fault == "minority" else 2]
        for port in lost:
            voters[port].kill()
            voters[port].wait()
        if fault == "minority":
            wait("surviving majority", lambda: healthy() == stores[1:])
            # Keep the store degraded longer than the original lease.
            while monotonic() - start < ttl + 2:
                assert route() == "east"
                sleep(0.5)
            print("voters=2 lease=renewed route=east")
        else:
            assert voters[stores[-1]].poll() is None
            wait("loss of consensus", lambda: not healthy() and route() is None)
            wait("primary demotion", lambda: all(not request(ports[n] + 2600, "primary") for n in nodes))
            while monotonic() - start < ttl + 2:
                assert route() is None
            evidence = [fenced(node) for node in nodes]
            assert all(evidence)
            print(f"voters=1 route=none east={evidence[0]} west={evidence[1]}")

    retries = 0
    while True:
        writer = route()
        if writer:
            if fault == "leader":
                assert writer == "west" and fenced("east") == "offline"
            if fault == "minority":
                assert writer == "east"
            assert sql(writer, "SELECT record_sale(2,275)", "clerk") is True
            break
        retries += 1
        if retries == 2 and fault == "quorum":
            for port in lost:
                voters[port] = voter(port)
            lost = []
            print("restoring voters")
        if monotonic() - start > 55:
            raise RuntimeError("Retry budget exhausted")
        sleep(0.5)
    elapsed = round(1000 * (monotonic() - start))
    print(f"ack=2 writer={writer} elapsed_ms={elapsed} retries={retries}")
    assert sql(writer, "SELECT record_sale(2,275)", "clerk") is False, "Unsafe retry"
    if fault == "leader":
        patroni("east")
    for port in lost:
        voters[port] = voter(port)
    follower = next(n for n in nodes if n != writer)
    wait("three voters", lambda: healthy() == stores)
    wait(
        "rejoin",
        lambda: sql(follower, "SELECT EXISTS(SELECT FROM pg_stat_wal_receiver WHERE status='streaming')"),
    )
    assert route() == writer and fenced(follower) == "25006"
    assert sql(writer, "SELECT record_sale(3,390)", "clerk") is True
    ledger = "SELECT array_agg(ARRAY[id,cents] ORDER BY id) FROM sales"
    expected = [[1, 150], [2, 275], [3, 390]]
    assert sql(writer, ledger) == expected
    wait("ledger", lambda: sql(follower, ledger) == expected)
    print(
        f"Verified {release} {fault} voters=3 writer={writer} follower={follower} probe=25006 ledger=150,275,390."
    )


try:
    drill()
except Exception:
    for node in nodes:
        log = Path(node + ".log")
        if log.exists():
            print(log.read_text()[-2500:])
    raise

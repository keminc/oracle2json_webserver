<div align="center">

# oracle2json web server

**Turn any Oracle SQL query into a cached JSON endpoint — in three lines of YAML.**

[![Python](https://img.shields.io/badge/python-3.8%2B-3776AB?logo=python&logoColor=white)](https://www.python.org/)
[![Oracle](https://img.shields.io/badge/Oracle-python--oracledb-F80000?logo=oracle&logoColor=white)](https://python-oracledb.readthedocs.io/)
[![Grafana](https://img.shields.io/badge/Grafana-Infinity%20ready-F46800?logo=grafana&logoColor=white)](https://grafana.com/grafana/plugins/yesoreyeram-infinity-datasource/)
[![License](https://img.shields.io/badge/license-Apache%202.0-blue)](LICENSE)

[Quick start](#-quick-start) •
[Configuration](#%EF%B8%8F-configuration) •
[API](#-api) •
[Grafana](#-grafana-integration) •
[Operations](#-operations)

</div>

---

## What is it?

A small, dependency-light HTTP service that runs predefined SQL queries against Oracle and returns the result as JSON.
You describe a query in a YAML file, and it becomes a `GET` endpoint.

It pairs perfectly with the free [Grafana Infinity](https://grafana.com/grafana/plugins/yesoreyeram-infinity-datasource/) plugin — a way to show Oracle data in Grafana **without the paid Oracle datasource**.

```console
$ curl https://my-server/balances
[{"ACCOUNT_NAME": "My company", "BALANCE": "811.05", "REQUEST_ID": 7687}]
```

## ✨ Features

- **SQL → endpoint** — add a query to `config/sql.lib.yml`, get `GET /<query-name>`. No code changes, no restart.
- **Result caching** — per-query TTL keeps the load off your database.
- **Multiple databases** — each query can use its own named connection.
- **Server-side post-processing** — `filter`, `fields`, `sort`, `limit` query parameters.
- **Grafana time range support** — `from` / `to` work directly with `$__from` / `$__to`.
- **HTTPS out of the box** — or plain HTTP, one switch in the config.
- **Health & statistics endpoints** — `/health` and `/status` for monitoring.
- **Thin or Thick Oracle client** — Thick mode for databases with legacy password verifiers.
- **Self-healing** — a watchdog restarts the service if it stops answering.

## 🧭 How it works

```mermaid
flowchart LR
    C["Grafana / curl"] -- "GET /query-name?filter=..." --> S["server_JSON.py"]
    S --> Q{"Fresh cache?"}
    Q -- yes --> F["Filters: time, filter, sort, fields, limit"]
    Q -- no --> O[("Oracle DB")]
    O -- "rows" --> K["cache/*.json"]
    K --> F
    F -- "JSON" --> C
```

Filters are applied **after** the cache, so any combination of query parameters is served from a single cached result — the database is queried at most once per TTL.

## 🚀 Quick start

**1. Clone and install dependencies**

```bash
git clone https://github.com/keminc/oracle2json_webserver.git
cd oracle2json_webserver
pip install -r requirements.txt
```

**2. Describe a connection and a query** in `config/sql.lib.yml`

```yaml
server:
  use_ssl: false
  http_server_port: 8080

db_connections:
  - name: "DWH"
    user: "dbuser"
    dsn: "oracle.my.com/DWH"

status:
  sql: "SELECT 'db test is ok' AS result FROM dual"
  connection: "DWH"
```

**3. Provide the password** as a base64-encoded environment variable named `<connection name>_token`

```bash
export DWH_token="$(echo -n 'my-db-password' | base64)"
```

**4. Run**

```bash
python3 server_JSON.py
```

**5. Try it**

```console
$ curl http://localhost:8080/status
```

Open `http://localhost:8080/` in a browser to see the built-in help page with the list of all configured endpoints.

## ⚙️ Configuration

Everything lives in a single file: [`config/sql.lib.yml`](config/sql.lib.yml).

### Server

| Key | Default | Description |
|---|---|---|
| `server.use_ssl` | `true` | Serve HTTPS. Certificate and key are read from `ssl/monitoring_api.pem` and `ssl/monitoring_api.privkey.pem` |
| `server.http_server_port` | `443` | Listening port |
| `server.default_cache_timeout_s` | `15` | Cache lifetime (seconds) for queries without their own `cache_timeout_s` |

### Database connections

```yaml
db_connections:
  - name: "DWH"            # password is taken from env var DWH_token
    user: "dbuser"
    dsn: "oracle.my.com/DWH"
  - name: "DWH2"           # password is taken from env var DWH2_token
    user: "db_user"
    dsn: "oracle.my.com/DWH2"
```

Passwords are never stored in files. For each connection the service reads the environment variable `<name>_token`, which must contain the **base64-encoded** password.

> [!NOTE]
> The first connection in the list is the default one. If its credentials are missing or invalid, query endpoints respond with `HTTP 503`, and `/health` reports `"db_credentials": "invalid"`.

### Queries

Every other top-level key in the file is an endpoint:

```yaml
balances:                      # → GET /balances
  sql: "SELECT account_name, balance FROM accounts"
  connection: "DWH"            # optional, defaults to the first connection
  cache_timeout_s: 60          # optional, defaults to server.default_cache_timeout_s

all-transfers:                 # → GET /all-transfers
  sql: "transfers.sql"         # a value ending with .sql is loaded from the sql/ directory
  connection: "DWH2"
```

| Key | Required | Description |
|---|---|---|
| `sql` | yes | Inline SQL text, or the name of a `*.sql` file in the `sql/` directory |
| `connection` | no | Name of a connection from `db_connections` |
| `cache_timeout_s` | no | Cache lifetime for this query, in seconds |

The config is re-read on every request, so new queries are available immediately. Endpoint names must be at least 3 characters long.

> [!TIP]
> Define a query named `status` (for example `SELECT 'ok' AS result FROM dual`) — the `/status` endpoint uses it to check that the database is reachable.

### Oracle Thick mode

By default the service uses the python-oracledb **Thin** client, which needs no Oracle software installed.
If your database uses a password verifier the Thin client does not support (error `DPY-3015`), switch to Thick mode:

| Variable | Description |
|---|---|
| `ORACLE_USE_THICK_MODE` | `true` / `yes` / `on` / `1` to enable Thick mode |
| `ORACLE_CLIENT_LIB_DIR` | Path to the Oracle Instant Client directory. If omitted, the system library search path is used |

## 📡 API

### Endpoints

| Path | Description |
|---|---|
| `GET /` | HTML help page with the list of configured endpoints |
| `GET /<query-name>` | Run the query (or return its cached result) as JSON |
| `GET /health` | Liveness check: `{"status": "ok", "db_credentials": "ok"}` |
| `GET /status` (alias `/stat`) | Service start time, per-endpoint request counters and durations, database check |

### Response format

An array of objects, one per row. Keys are the column names as returned by Oracle:

```json
[
  {"COUNTRY": "Armenia", "CUR_ISO": "AMD", "ENABLED": 1},
  {"COUNTRY": "Australia", "CUR_ISO": "AUD", "ENABLED": 1}
]
```

Integers and strings keep their type; all other values (dates, decimals, etc.) are returned as strings.

Errors are returned as an object:

```json
{"ERROR": "Unknown SQL."}
```

### Query parameters

| Parameter | Format | Example |
|---|---|---|
| `filter` | `field:operator:value`. Repeat the parameter to combine conditions (AND). Use `*` as the field to search all fields | `?filter=status:eq:success`<br>`?filter=*:contains:timeout` |
| `fields` | Comma-separated list of fields to return | `?fields=country,cur_iso` |
| `sort` | `field` (ascending) or `field:desc` | `?sort=balance:desc` |
| `limit` | Maximum number of rows | `?limit=10` |
| `from` / `to` | Time range: epoch milliseconds or a date string (`2026-01-31`, `2026-01-31 12:00:00`, `2026-01-31T12:00:00`) | `?from=1700000000000&to=1700100000000` |
| `time_field` | Field to apply `from` / `to` to. If omitted, the first date-like field of the first row is used | `?time_field=created_at` |

Field names are case-insensitive. Processing order: time range → `filter` → `sort` → `fields` → `limit`.

### Filter operators

| Operator | Meaning |
|---|---|
| `eq` / `neq` | Equal / not equal (case-insensitive) |
| `contains` | Contains substring (case-insensitive) |
| `gt` / `lt` | Greater than / less than (numeric) |
| `gte` / `lte` | Greater or equal / less or equal (numeric) |
| `in` | Matches any value from a comma-separated list: `country:in:IND,ARM,AUS` |

### Examples

```http
GET /balances
GET /balances?fields=WALLET,BALANCE&sort=BALANCE:desc&limit=5
GET /all-transfers?filter=status:eq:success&filter=amount:gte:100
GET /all-transfers?from=1700000000000&to=1700100000000&time_field=created_at
GET /countries?filter=country:contains:Rus&fields=country,cur_iso
GET /errors?filter=*:contains:timeout
```

## 📊 Grafana integration

1. Install the [Infinity](https://grafana.com/grafana/plugins/yesoreyeram-infinity-datasource/) data source plugin.
2. Add a query with **Type** `JSON`, **Source** `URL`, **Format** `Table`, **Method** `GET`, and the endpoint URL:

![Grafana Infinity query settings](images/grafana-nifinity.JPG)

3. Build your panel:

![Grafana table panel built on oracle2json data](images/grafana-data.JPG)

To make a panel follow the dashboard time picker, pass Grafana's built-in variables:

```text
https://my-server/all-transfers?from=${__from}&to=${__to}
```

## 🛠 Operations

### Service management

```bash
./run.sh start | stop | restart | status
```

| Command | What it does |
|---|---|
| `start` | Loads `<name>_token` variables, starts the server in the background, then starts the watchdog |
| `stop` | Stops the server and the watchdog |
| `restart` | Updates the code from git, then `stop` + `start` |
| `status` | Shows whether the service is listening on the configured port |

Both scripts look for the application in `$APP_DIR` (default `/opt/scripts/ora2json_webserv`) and fall back to their own directory if it does not exist.

> [!WARNING]
> `run.sh restart` runs `git fetch` and `git reset --hard` to the upstream branch. Uncommitted local changes to tracked files — including edits to `config/sql.lib.yml` — will be lost.

### Watchdog

`service_check.sh` is started by `run.sh` and polls `/health` every 5 seconds. If the service does not answer — whether it crashed or hung — it is stopped and started again (without the git update that `restart` performs). The watchdog also trims log files that grow beyond 4 MB.

### Console mode

A query can be executed without the web server — useful for cron jobs and for warming up the cache. Run from the project root:

```bash
python3 -m modules.request2oracle <query-name>
```

The exit code is `0` if the query returned data and `1` otherwise.

## 📁 Project structure

```text
oracle2json_webserver/
├── server_JSON.py            # HTTP server: routing, /health, /status, help page
├── run.sh                    # service management: start | stop | restart | status
├── service_check.sh          # watchdog: health polling, restart, log trimming
├── help.html                 # template of the built-in help page
├── requirements.txt
├── config/
│   ├── sql.lib.yml           # server settings, DB connections and queries
│   └── config.py             # config loader, credentials handling
├── modules/
│   ├── request2oracle.py     # Oracle access and caching; also usable from the console
│   ├── json_filter.py        # filter / fields / sort / limit
│   ├── json_time_filter.py   # from / to time range filter
│   └── tech_func.py          # logging and config helpers
├── sql/                      # *.sql files referenced from sql.lib.yml
├── ssl/                      # TLS certificate and private key
├── cache/                    # cached query results (JSON)
└── logs/                     # service logs
```

## 🔒 Security notes

- The service has **no authentication**: anyone who can reach the port can read every configured query. Keep it inside a trusted network or behind a reverse proxy.
- Only queries defined in the config can be executed — clients cannot send arbitrary SQL.
- Use a read-only database account with access limited to the data you intend to publish.
- Replace the certificate and key in `ssl/` with your own before using HTTPS.

## 📄 License

Distributed under the [Apache License 2.0](LICENSE).

---

<div align="center">

Questions and suggestions are welcome — feel free to [open an issue](https://github.com/keminc/oracle2json_webserver/issues).

</div>

# okkama-clickhouse

[ClickHouse](https://clickhouse.com) client for [Okkama](https://github.com/Okkama-lang/okkama):
a Blade package (`clickhouse`) in pure Okkama over ClickHouse's
[HTTP interface](https://clickhouse.com/docs/interfaces/http). No native code and no Rust SDK.

Status: 0.1.0, work in progress on branch `work/clickhouse-package`. Not released, not tagged,
not published to any registry.

License: MIT OR Apache-2.0, at your option; see [License](#license).

CI: [![CI](https://github.com/Okkama-lang/okkama-clickhouse/actions/workflows/ci.yml/badge.svg?branch=work/clickhouse-package)](https://github.com/Okkama-lang/okkama-clickhouse/actions/workflows/ci.yml) — first full run on this branch: [47230263279](https://github.com/Okkama-lang/okkama-clickhouse/actions/runs/47230263279) (push) and [47230273318](https://github.com/Okkama-lang/okkama-clickhouse/actions/runs/47230273318) (pull request), both jobs green with every suite run.

## Requirements and compatibility

| Component | Version | Notes |
|---|---|---|
| Okkama / Blade | 0.7.2 (released archives, checksum verified) | pure Okkama: `blade sync`, `blade run`; no `[native]` |
| ClickHouse | 26.8.54.12 (LTS, `clickhouse/clickhouse-server:26.8.54.12`) | tested; needs the HTTP interface (8123, or 8443 with TLS) |

Mid-stream exceptions are recognised through the `X-ClickHouse-Exception-Tag` header that
current servers send; an older server that does not send it is not supported (see Limits).

| Platform | Unit tests, live suites, quickstart through a clean Blade project |
|---|---|
| macOS arm64 | verified locally |
| Linux x86_64 | verified locally with the released Linux archive under Docker emulation; CI (GitHub Actions, `ubuntu-24.04`) |

## Install

A project depends on the package by path or git like any Blade package:

```toml
[dependencies]
clickhouse = { path = "../okkama-clickhouse", version = "0.1.0" }
```

`blade sync` installs it into `pkg/clickhouse`; the program imports it as
`import "pkg/clickhouse/src/clickhouse" take ClickHouse, Value, ...;`. There is nothing to build.

From a clean checkout the whole path (copy into a fresh project as `pkg/clickhouse`, `blade sync`,
`blade build`, `blade run` of the quickstart with its output compared, every live suite) is one
script, see [Tests](#tests).

## Quickstart

This is `examples/quickstart.ok`, run by `scripts/okkama-tests.sh` through `blade run` in a clean
Blade project; its output is compared with `examples/quickstart.out` (shown below), and
`scripts/check-readme.sh` keeps both identical to this README. It expects
`OKKAMA_CLICKHOUSE_URL`, `OKKAMA_CLICKHOUSE_USER` and `OKKAMA_CLICKHOUSE_PASSWORD`.

<!-- quickstart:begin -->
```okkama
module quickstart;

import "pkg/clickhouse/src/clickhouse" take ClickHouse, Value, ClickHouseError, InsertFailed;
import "os/environment" take Environment;
import "io/stdout" take Stdout;
import "time/clock" take Instant;
import "time/duration" take Duration;

async main() is int {
    let env = Environment();
    let out = Stdout();
    // Credentials go in headers; https:// with ca: (PEM text) for TLS.
    let db = ClickHouse(
        url: env.text("OKKAMA_CLICKHOUSE_URL"),
        user: env.text("OKKAMA_CLICKHOUSE_USER"),
        password: env.text("OKKAMA_CLICKHOUSE_PASSWORD")
    );

    await db.execute("DROP TABLE IF EXISTS quickstart_orders");
    await db.execute(
        "CREATE TABLE quickstart_orders (id UInt64, customer String, total Decimal(18, 2), " +
            "placed DateTime64(3, 'Europe/Berlin'), tags Array(String), note Nullable(String)) " +
            "ENGINE = MergeTree ORDER BY id"
    );

    // Insert: each value is checked against its column's type before sending.
    let placed = Instant(Duration(seconds: 1767225600.rat() + 250 / 1000));
    let inserted = await db.insert(table: "quickstart_orders", rows: [
        [
            Value.integer(1),
            Value.text("Ada"),
            Value.decimal(1999 / 100),
            Value.instant(placed),
            Value.array([Value.text("new")]),
            Value.nothing
        ],
        [
            Value.integer(2),
            Value.text("Grace"),
            Value.decimal(5.rat()),
            Value.instant(placed),
            Value.array([]),
            Value.text("gift")
        ]
    ]);
    out.writeln("inserted ", inserted.rows(), " rows");

    // Parameters fill {name:Type}; values never become query text.
    let rows = await db.rows(
        "SELECT id, customer, total, placed, tags, note FROM quickstart_orders " +
            "WHERE total > {min:Decimal(18, 2)} ORDER BY id",
        ["min": Value.decimal(1 / 100)]
    );
    for rows -> row {
        let note = if row.absent("note"): "-" else: row.text("note");
        out.writeln(
            row.int("id"),
            " ",
            row.text("customer"),
            " ",
            row.rat("total"),
            " ",
            row.instant("placed"),
            " ",
            row.field("tags").items().size(),
            " ",
            note
        );
    }

    // A stream holds one chunk at a time, whatever the size of the result.
    let stream = await db.stream("SELECT number FROM numbers(1000000)");
    let first = await stream.next();
    out.writeln("first streamed: ", (first else panic "empty").int("number"));
    stream.close();

    // Typed errors: ClickHouse's code and name, and what an insert stored.
    let error = try {
        await db.rows("SELECT * FROM quickstart_missing");
        "none";
    }
    catch ClickHouseError.server(code, name, _, _) {
        code.string() + " " + name;
    };
    out.writeln("error: ", error);
    let refused = try {
        await db.insert(table: "quickstart_orders", rows: [[
            Value.integer(-1),
            Value.text("x"),
            Value.decimal(1 / 1000),
            Value.instant(placed),
            Value.array([]),
            Value.nothing
        ]]);
        "stored";
    }
    catch InsertFailed.not_inserted(committed, cause) {
        committed.string() + " stored; " + cause.text();
    };
    out.writeln("refused: ", refused);

    await db.execute("DROP TABLE quickstart_orders");
    0;
}
```
<!-- quickstart:end -->

Output:

<!-- quickstart-output:begin -->
```text
inserted 2 rows
1 Ada 1999/100 2026-01-01T00:00:00.25Z 1 -
2 Grace 5 2026-01-01T00:00:00.25Z 0 gift
first streamed: 0
error: 60 UNKNOWN_TABLE
refused: 0 stored; ClickHouseError.invalid_argument("column id: -1 does not fit UInt64")
```
<!-- quickstart-output:end -->

TLS (a fragment; `File` and `Path` come from `fs/file` and `fs/path`):

```okkama
let db = ClickHouse(url: "https://clickhouse.example.net:8443", user: "app", password: secret,
    ca: File(path: Path("ca.pem")).text().content());
```

## API

`import "pkg/clickhouse/src/clickhouse" take ClickHouse, Value, Row, ...;` Calls with defaulted
parameters are either fully positional or fully named; Okkama does not mix the two.

### `ClickHouse`: the client

`ClickHouse(url:, user:, password:, database:, ca:, settings:, timeout:, connect_timeout:,
compression:, max_row_bytes:, connections:)`, every part optional:

| Parameter | Default | Meaning |
|---|---|---|
| `url` | `http://localhost:8123` | `http://` or `https://`, host, port, optional path prefix. Credentials, a query or a fragment in it are refused (`invalid_config`). |
| `user`, `password` | `default`, `""` | sent as `X-ClickHouse-User` / `X-ClickHouse-Key` headers, never in the URL |
| `database` | `default` | the `database` of every statement |
| `ca` | `""` (system roots) | PEM text of the CA that signed the server certificate |
| `settings` | `[:]` | ClickHouse settings sent with every statement (`["max_threads": "4"]`) |
| `timeout` | 300 s | per statement: sent as `max_execution_time`; the client waits for the answer, and for every pause in it, `timeout` plus a grace of the same length (at most 10 s) |
| `connect_timeout` | 10 s | TCP and TLS |
| `compression` | `false` | ask for compressed answers (Brotli or gzip), decoded by the HTTP client |
| `max_row_bytes` | 64 MiB | the largest single row a result may have |
| `connections` | 8 | connections kept by the pool |

| Action | What it does |
|---|---|
| `async execute(sql, parameters, settings, query_id) is Summary` | a statement without rows (DDL, `INSERT ... SELECT`, `ALTER`, `SYSTEM`); waits until it ends (`wait_end_of_query=1`) and answers ClickHouse's summary: `query_id()`, `read_rows()`, `written_rows()`, `result_rows()` |
| `async rows(sql, parameters, settings, query_id, max_bytes) is @Row` | the whole result in memory; `too_large` beyond `max_bytes` of RowBinary (64 MiB by default) |
| `async stream(sql, parameters, settings, query_id) is RowStream` | the result as it arrives: `columns()` at once, rows with `for await` |
| `async insert(table, rows, columns, database, batch_rows, batch_bytes, settings) is Inserted` | `rows` is `@@Value` or any `RowSource` (`async next() is Maybe<@Value>`); see Inserts |
| `async kill(query_id) is bool` | `KILL QUERY WHERE query_id = ... SYNC`; whether it was running |
| `async running(query_id) is bool` | whether it shows in `system.processes` |
| `async ping() is bool` | `GET /ping` |
| `close()`, `closed()` | closes the pool (also at the end of the client's scope) |

`parameters` is `%string:Value` and fills `{name:Type}` placeholders; `settings` adds to the
client's. `query_id` defaults to a random UUID; every error that concerns a statement carries it.

### Results

| Type | What it is |
|---|---|
| `RowStream` | `columns() is @Column`, `query_id()`, `async next() is Maybe<Row>` (so `for await stream -> row`), `close()`; closed at the end of its scope |
| `Column` | `name()`, `type()` (as the server spells it, `DateTime64(6, 'Asia/Tokyo')`), `string()` |
| `Row` | `columns()`, `values() is @Value`, `field(name) is Field`, `value(name) is Value`, and readers by name: `int`, `rat`, `float`, `boolean`, `text`, `bytes`, `date`, `instant`, `uuid`, `absent` (NULL) |
| `Field` | one value with the same readers, plus `value()`, `maybe() is Maybe<Field>`, `items()` (Array, Tuple), `keys()` and `values()` (Map) |

A reader for another kind throws `wrong_type(column, wanted, found)`; on NULL it throws
`null_value(column)`; a missing column is `no_column(name)`.

### Type mapping

Results are read as `RowBinaryWithNamesAndTypes`, inserts written as `RowBinary`, so nothing is
parsed from text and nothing is rounded.

| ClickHouse | `Value` case (read) | Okkama type | Insert accepts | Notes |
|---|---|---|---|---|
| `Int8` ... `Int256`, `UInt8` ... `UInt256` | `integer` | `int` (unbounded) | `integer`, `boolean` | out of range: `invalid_argument` |
| `Float32`, `Float64`, `BFloat16` | `floating`, or `special` | `float` | `floating`, exact `integer`, `special` | NaN, +inf, -inf are `Value.special(FloatSpecial.nan / infinity / negative_infinity)`: Okkama floats are always finite. Float32 is rounded to the nearest binary32 on insert, as ClickHouse does; BFloat16 must be exact |
| `Decimal(P, S)`, `Decimal32/64/128/256(S)` | `decimal` | `rat`, exact | `decimal`, `integer` | more than `S` decimal places, or more than `P` digits: refused |
| `Bool` | `boolean` | `bool` | `boolean` | |
| `String` | `text` if UTF-8, else `bytes` | `string` / `@byte` | `text` (UTF-8), `bytes` | `Row.bytes` reads both |
| `FixedString(N)` | `text` / `bytes`, with the zero padding | `string` / `@byte` | `text`, `bytes` up to N bytes (padded) | |
| `Date`, `Date32` | `date` | `time/date.Date` | `date` | ranges 1970-01-01..2149-06-06, 1900-01-01..2299-12-31 |
| `DateTime[(zone)]` | `instant` | `time/clock.Instant` | `instant` with whole seconds | 1970..2106-02-07 |
| `DateTime64(P[, zone])` | `instant` | `Instant`, nanosecond exact | `instant` with at most P fractional digits | the zone is the column's (`Column.type()`), the instant is absolute; 1900-01-01 .. 2299-12-31 and the Int64 tick range (2262-04-11 for P = 9) |
| `UUID` | `uuid` | `uuid/value.Uuid` (a `UuidText`) | `uuid`, `text` | compare with `string()` or `order()` across Uuid implementations |
| `IPv4`, `IPv6` | `text` | `string` | `text` | an IPv4 into IPv6 becomes `::ffff:a.b.c.d` |
| `Enum8`, `Enum16` | `text` (the name) | `string` | `text` (name), `integer` (code) | an unknown name or code is refused |
| `Nullable(T)` | `nothing` or T | | `nothing` or T | `nothing` into a non-Nullable column is refused |
| `LowCardinality(T)` | as T | | as T | |
| `Array(T)` | `array(items)` | `@Value` | `array` | |
| `Tuple(...)`, named or not | `tuple(items)` | `@Value` | `tuple` with as many items | names are not kept |
| `Map(K, V)` | `map(keys, values)` | two `@Value` in the server's order | `map` | |
| `SimpleAggregateFunction(f, T)` | as T | | as T | |
| `Nothing` (`NULL`, `[]`) | `nothing` | | | |
| anything else (`JSON`, `Variant`, `Dynamic`, `Object`, `AggregateFunction`, `Time`, `Interval`, geo types other than tuples/arrays, ...) | | | | `unsupported_type(column, type)` before the first row: `CAST` it (to `String` for `JSON`) |

Parameters (`{name:Type}`) take the same `Value` cases. They are sent as `param_name` fields of
the URL in ClickHouse's escaped text form (quoted inside arrays, tuples and maps; binary bytes as
`\xHH`), and the server parses them as the placeholder's type. A rat without a finite decimal form
(1/3) is refused. Identifiers cannot be parameters of `insert`: the package quotes the table and
column names itself (backquotes, with escapes).

## Semantics

**Statements are independent HTTP requests.** There is no session: no temporary tables, no `SET`
that lasts; use `settings`. Tasks may share one client; the pool holds up to `connections`
connections.

**Streams hold one chunk and one partial row.** A row larger than `max_row_bytes` fails with
`too_large`. Rows reach the caller in order as they are decoded; when the server raises an
exception after rows were sent (ClickHouse marks it with the `X-ClickHouse-Exception-Tag`
block), the stream yields the rows before it, then throws `server(...)`. `rows()` is a stream
collected in memory, bounded by `max_bytes`.

**Inserts go in batches**, one `INSERT INTO db.table (columns) FORMAT RowBinary` per batch of at
most `batch_rows` rows (100 000) and `batch_bytes` bytes (16 MiB), each waiting for the server to
finish (`wait_end_of_query=1`). The column types come from `DESCRIBE TABLE` first; `columns: []`
means every column except `MATERIALIZED` and `ALIAS` ones. Every value is checked against its
column's type before its batch is sent. Batch n runs as query `insert_id-n` with
`insert_deduplication_token` set to that id. The result is `Inserted` (`rows()`, `batches()`,
`insert_id()`). A failure is `InsertFailed`, which says what is stored:

| Case | Meaning |
|---|---|
| `not_inserted(rows_committed, cause)` | the failing batch is not stored: refused before sending (`invalid_argument`, unknown column, ...), not sent (`connect_failed`), or answered by a ClickHouse exception (`server`). The `rows_committed` rows of earlier batches are stored. |
| `uncertain(rows_committed, batch_rows, query_id, cause)` | the batch was sent and the answer was lost (`timeout`, `disconnected`): it may or may not be stored. **It is never sent again.** Look it up by `query_id` in `system.query_log`, or retry it on a table with deduplication (replicated tables, or `non_replicated_deduplication_window` for MergeTree): the same token makes the retry safe there. |

A batch is one block for the server as long as it is smaller than `max_insert_block_size`
(about one million rows by default), so a server exception means nothing of it was stored; a
batch whose rows go to several partitions is written as several parts, and ClickHouse does not
promise all-or-nothing across them. Keep batches within one partition when that matters.

**Timeouts.** The server enforces `max_execution_time` (`server(159, "TIMEOUT_EXCEEDED", ...)`); the
client stops waiting after `timeout` plus the grace (`timeout(phase, query_id)`, phase `headers`
or `body_idle`), and `connect_timeout` bounds connecting (`connect_failed`). Pass
`settings: ["max_execution_time": "0"]` to leave only the client's limit.

**Cancellation.** Locally: close the stream, let it leave its scope, or cancel the task that
awaits; the connection is dropped. For a `SELECT` the server then cancels the query too
(`cancel_http_readonly_queries_on_client_close=1`; reads also ask for a progress header each
second, which is how the server notices the dropped connection while it computes). ClickHouse
26.8 also stops a write (`INSERT ... SELECT`, `ALTER`, ...) when it notices that the connection
closed, but a proxy or port forwarder between client and server may keep the server's side open
(Docker Desktop's port forwarding does), and then the statement runs on; a write stopped midway
may have done part of its work. `kill(query_id)` stops a statement for certain (the waiting
client then gets `server(394, "QUERY_WAS_CANCELLED", ...)`), and `running(query_id)` shows
whether it still runs. The live suite checks these in `system.processes`.

**Errors.** Everything except `InsertFailed` is `ClickHouseError`:

| Case | Statement sent? | Meaning |
|---|---|---|
| `invalid_config(message)` | no | `ClickHouse(...)` refused its settings |
| `invalid_argument(message)` | no | a parameter, setting or value refused before sending |
| `connect_failed(message)` | no | refused, unreachable, DNS, connect timeout, TLS handshake or certificate |
| `server(code, name, message, query_id)` | yes | a ClickHouse exception: `60 UNKNOWN_TABLE`, `62 SYNTAX_ERROR`, `516 AUTHENTICATION_FAILED`, `159 TIMEOUT_EXCEEDED`, ... |
| `timeout(phase, query_id)` | **unknown** | no answer in time; the connection is dropped (see Cancellation) |
| `disconnected(message, query_id)` | **unknown** | the connection broke after sending |
| `protocol(message)` | yes | an answer the package cannot read: a `FORMAT` clause in the statement, a result cut inside a row |
| `unsupported_type(column, type)` | yes | a result column of a type in no row of the mapping |
| `too_large(limit)` | yes | a row over `max_row_bytes`, a `rows()` result over `max_bytes` |
| `no_column`, `wrong_type`, `null_value`, `not_utf8`, `not_finite` | - | reading a `Row` or `Field` |
| `closed` | no | the client was closed |

## Limits

- HTTP only; the native TCP protocol is not implemented (see `docs/design.md`).
- Types outside the mapping are refused with `unsupported_type`; `CAST` them in the query.
- Do not write `FORMAT` in a query: the package chooses it (`protocol` error otherwise).
- No sessions, no `async_insert` handling of its own (it can be set as a setting), no client
  certificates (mutual TLS), no proxies, no HTTP/2.
- The server must send `X-ClickHouse-Exception-Tag` for mid-stream exceptions to be recognised;
  with an older server an exception after the first row would be read as data and end as a
  `protocol` error or wrong values. Tested with 26.8 only.
- Without `compression` the client sends `Accept-Encoding: identity`: the HTTP client of Okkama
  0.7.2 caps decoded bodies at its body limit even when they are streamed (Okkama #1297).
- Decoding is pure Okkama: about 0.5 million rows of three columns a second on an Apple M-series
  machine.

## Security

- The password travels only in the `X-ClickHouse-Key` header, never in the URL; use `https://`
  for anything but a local server. A URL with credentials is refused.
- No message of the package contains the password; the live suite checks that a failed login does
  not echo it. ClickHouse's own exception texts may contain the user name, the query text and
  parameter values (for example `Value ... cannot be parsed`): treat `server` messages as
  sensitive when queries carry personal data.
- Values never become query text: parameters go as typed `param_*` fields, inserts as RowBinary.
  Table and column names given to `insert` are quoted by the package.
- Setting names are checked (letters, digits, `_`) and the ones the package sets itself
  (`query_id`, `database`, `default_format`, `param_*`, ...) are refused.
- TLS verifies the certificate chain and the host name with the CA given in `ca` (or the system
  roots); a wrong CA or name is `connect_failed` before anything is sent.
- The test password in `scripts/test-env.sh` is a throwaway value for a local container.

## Tests

Unit tests live next to the code: `okkama run -t src/clickhouse.ok` (type parser, RowBinary
reading and writing at every edge, parameter text, stream decoding in pieces, exception
parsing).

Live suites in `tests/` run against a real server:

| Suite | Checks |
|---|---|
| `types` | every supported type at its edges through insert and select, compared exactly and in the server's own `toString`; parameters of every kind, an injection-looking string returned verbatim; values the server computes |
| `streaming` | three tasks sharing one client; 2 million rows streamed and an insert of 500 000 generated rows in 5 batches, both under `--max-memory 96M` (holding 500 000 such rows at once exceeds that budget); `batch_bytes`; `max_bytes`; compressed answers |
| `errors` | exception code and name, a mid-stream exception after its rows, wrong password not echoed, unreachable servers, refusals before sending, `InsertFailed.not_inserted` with the committed count, an `uncertain` insert that the server then completes |
| `cancel` | closing a stream and cancelling a task stop a `SELECT` on the server; `kill` stops a write in flight; a write whose task was cancelled is gone after `kill`; client and server timeouts (all observed in `system.processes`) |
| `tls` | HTTPS with the test CA; another CA and another host name refused |

Run everything from a clean checkout (Docker, OpenSSL and `curl` needed):

```sh
scripts/install-okkama.sh 0.7.2 macos-aarch64 "$HOME/okkama-0.7.2"   # or linux-x86_64; checks the .sha256
export PATH="$HOME/okkama-0.7.2/bin:$PATH"
okkama run -t src/clickhouse.ok             # unit tests
scripts/server-up.sh                        # ClickHouse 26.8.54.12, HTTP and HTTPS, test certificates
scripts/okkama-tests.sh                     # clean Blade project: quickstart + all live suites
scripts/server-down.sh
```

`scripts/test-env.sh` holds the ports (18123, 18443), the image and the throwaway password; every
value can be overridden from the environment. `OKKAMA_CLICKHOUSE_CHECK_ONLY=1
scripts/okkama-tests.sh` only syncs, type-checks and lints the quickstart and the suites.

## CI

`.github/workflows/ci.yml` runs on pull requests and pushes with a read-only token:

- **okkama**: installs Okkama 0.7.2 from the release with its checksum, then `okkama fmt
  --check`, `okkama lint`, `okkama check`, the unit tests, the README check and the check-only
  Blade project.
- **live**: the same toolchain, ClickHouse 26.8.54.12 in Docker with HTTP and HTTPS, then
  `scripts/okkama-tests.sh`: a clean external Blade project with a copy of the package as
  `pkg/clickhouse`, `blade sync` / `build` / `run` of the quickstart with its output compared, and
  every live suite.

There is no native job: the package has no native code, so the unpublished Rust SDK (Okkama
#1238) does not block anything here.

## License

Licensed under either of

- Apache License, Version 2.0 ([LICENSE-APACHE](LICENSE-APACHE) or
  <https://www.apache.org/licenses/LICENSE-2.0>)
- MIT license ([LICENSE-MIT](LICENSE-MIT) or <https://opensource.org/licenses/MIT>)

at your option.

Unless you explicitly state otherwise, any contribution intentionally submitted for inclusion in
this package by you, as defined in the Apache-2.0 license, shall be dual licensed as above, without
any additional terms or conditions.

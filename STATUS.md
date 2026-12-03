# Status (work in progress, paused)

Paused on 2026-12-04 at a safe point. Nothing is pushed yet.

## Works (verified locally, macOS arm64, Okkama/Blade 0.7.2, ClickHouse 26.8.54.12)

- Pure Okkama over the HTTP interface, no native code: results as
  RowBinaryWithNamesAndTypes, inserts as RowBinary, parameters as `param_*`
  (escaped/quoted text), credentials in `X-ClickHouse-User`/`X-ClickHouse-Key`.
- Exact types: Int/UInt 8..256, Float32/64/BFloat16 (NaN/inf as
  `Value.special`), Decimal up to 76 digits as rat, Bool, String (UTF-8 text or
  bytes), FixedString, Date/Date32, DateTime/DateTime64 (instant, ns),
  UUID, IPv4/IPv6, Enum8/16, Nullable, LowCardinality, Array, Tuple, Map,
  SimpleAggregateFunction. Out-of-range values are refused, never rounded.
- Streams in bounded memory (2M rows under `--max-memory 96M`; holding 500k
  rows exceeds it), mid-stream exceptions (X-ClickHouse-Exception-Tag) thrown
  after the rows before them.
- Batched inserts from arrays or a `RowSource`; `InsertFailed.not_inserted`
  vs `InsertFailed.uncertain`; no resend; dedup token per batch.
- Cancellation: closing a stream / cancelling the task stops a SELECT on the
  server (progress headers); writes keep running until `kill(query_id)`;
  client and server timeouts typed. TLS with a custom CA; wrong CA or name is
  `connect_failed`.
- Unit tests in `src/clickhouse.ok`; live suites `tests/{types,streaming,
  errors,cancel,tls}.ok` all PASS against the container; README quickstart
  runs through a clean Blade project (`scripts/okkama-tests.sh`) and its
  output matches `examples/quickstart.out`.

## Remains (next steps, in order)

1. Rerun `scripts/okkama-tests.sh` end to end (the bash 3.2 empty-array fix in
   it is not rerun yet).
2. README in English (versions, install, tested quickstart between the markers
   `scripts/check-readme.sh` expects, type matrix, semantics, limits, security,
   tests), `docs/design.md` with the HTTP-vs-native decision.
3. `.github/workflows/ci.yml`: contents: read, Okkama 0.7.2 with sha256
   (`scripts/install-okkama.sh`), fmt/lint/check/unit, ClickHouse service with
   TLS for the live suites, clean external Blade run. No native job is needed
   (no SDK use).
4. Linux x86_64 run of the released Linux archive in Docker emulation.
5. Audit whole history, then push `main` and `work/clickhouse-package` to
   Okkama-lang/okkama-clickhouse, open a PR, drive CI, add the CI link.
6. File findings (below) after checking for duplicates.

## Findings to file (not filed yet)

- std http/client: the response decoder caps a decoded body at
  `HttpLimits.body_bytes` even when it is read piece by piece with
  `reading()`, and the client always offers `br, gzip`; worked around with
  `Accept-Encoding: identity`.
- `okkama man net/failure` synopsis shows `NetworkFailure.detailed` with four
  fields; the enum has three.
- x509 verification answers only `invalid_chain` for a test CA without
  explicit keyUsage/AKI (curl accepts it); the cause is not named.
- Already known: an index fallback cannot `throw` in 0.7.2 (#1267, fixed for
  0.7.3).

No license chosen: the owner decides.

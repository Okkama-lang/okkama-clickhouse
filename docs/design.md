# Design notes

## HTTP, in pure Okkama

ClickHouse offers a native TCP protocol and an HTTP interface. The package uses HTTP, written in
Okkama over the standard library's `http/client`, with no native extension:

- Everything the package needs is in the HTTP interface: query parameters (`param_*`), settings
  as URL fields, query ids, `KILL QUERY`, server-side limits, TLS, compression, and binary row
  formats.
- The native protocol would need a Rust extension through the Okkama Rust SDK (Okkama #1238),
  which is not published. A pure package builds with `blade sync` alone, runs wherever Okkama
  runs, and its CI has no job blocked on the SDK.
- Decoding speed was measured before deciding: a RowBinary decoder in Okkama reads several
  million simple values a second, and the whole path (HTTP, decoding, `Row` objects) about half a
  million rows of three columns a second. That is enough for a client; the server does the heavy
  work.

The SDK would be justified for the native protocol, or for LZ4/ZSTD block compression with
CityHash checksums (`compress=1`). Neither is needed: HTTP compression (gzip, Brotli) is decoded
by the HTTP client, and RowBinary is compact.

## Formats

- **Results: `RowBinaryWithNamesAndTypes`**, asked for with `default_format`. The head gives
  names and types; values are little-endian binary, so 256-bit integers, Decimal (scaled
  integers), DateTime64 ticks and NaN/inf are exact, and non-UTF-8 `String`s survive. JSON
  formats were rejected: they quote some numbers and not others depending on settings, cannot
  carry non-UTF-8 strings, and need text-to-number parsing for every value.
- **Inserts: `RowBinary`** with the column types from `DESCRIBE TABLE`. The package checks every
  value against its column (range, scale, precision, Enum names, date ranges) before sending, so
  the server never rounds or wraps a value silently.
- **Parameters**: ClickHouse parses a `param_*` field as the placeholder's type from its escaped
  text form; nested values use the quoted form. Instants go as Unix seconds with an exact decimal
  fraction, which every DateTime/DateTime64 placeholder accepts regardless of its zone.

## Streams and exceptions

A stream keeps a `StreamState`: the bytes of a row not yet whole, the decoded rows of the last
chunk, and how the result ended. Decoding a row that runs past the bytes throws an internal
`Short` and is retried when more bytes came; reads ask for at least as many bytes as are already
pending, so a large row costs a logarithmic number of retries.

When an exception happens after the first byte, ClickHouse appends
`\r\n__exception__\r\n<tag>\r\n<text>\n<size> <tag>\r\n__exception__\r\n` to the body, `<tag>`
being the random `X-ClickHouse-Exception-Tag` of the response, and may then cut the connection
without ending the chunked body. The decoder holds back the last `marker length - 1` bytes until
more arrive, so it never decodes the start of that block as a row. It stops at the marker,
hands out the rows before it, and throws the server's exception at the end, also when the
connection broke after the block.

With progress headers (below) the status line goes out early; an exception before the first row
then comes as a `200` with `X-ClickHouse-Exception-Code` and a plain-text body, which the package
treats like an error status.

## Cancellation

ClickHouse cancels a read-only HTTP query when the client goes away
(`cancel_http_readonly_queries_on_client_close`), but it only notices that when it writes. A
query that computes without output (`count()` over a large table) kept running after the client
closed. Reads therefore ask for `send_progress_in_http_headers` once a second, which gives the
server something to write. The client's header limit grows with the timeout so that those
headers fit. A write is stopped too when the server sees the connection close, but a port
forwarder may hide the close (on macOS, Docker Desktop's forwarding kept a cancelled
`INSERT ... SELECT` running, while the same cancellation from inside the container's network
stopped it). `kill(query_id)` is the explicit, certain stop.

## Inserts and uncertain outcomes

Each batch is a separate `INSERT` that waits for the end of the query (`wait_end_of_query=1`), so
the status reflects the outcome. The classification follows the moment of the failure: before
the request was written means not inserted; a ClickHouse exception means rejected; a lost answer
after sending means unknown. A batch with an unknown outcome is never resent; its query id doubles
as `insert_deduplication_token`, so a caller that retries on a deduplicating table gets
exactly-once.

## Okkama 0.7.2 notes

- The HTTP client offers `br, gzip` on every request and caps decoded bodies, streamed ones
  included, at its body limit (#1297): the package sends `Accept-Encoding: identity` unless
  `compression` is on, and sets a large body limit, bounding error bodies itself.
- An index fallback cannot `throw` in 0.7.2 (#1267, fixed for 0.7.3); the parser uses small
  helpers instead.
- x509 verification needs an `authorityKeyIdentifier` in the leaf (#1299); the test certificates
  carry one.

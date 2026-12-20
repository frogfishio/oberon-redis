# Redis · incremental RESP and ordered pipelines

Phase 6 proposal. Depend on stdlib only. Build a binary-safe RESP2 codec
first. Keep the optional network client independent of an async scheduler.
Defer RESP3 push messages, pub/sub mode, clustering and credential handling.

## First use and public surface

Encode one command at a time into a caller-owned packet. A request ID is
published only once the complete packet fits and a reply slot is reserved.

```oberon
Redis.Init(client, limits);
status := Redis.Get(client, key, 0, used, packet, written, id);
IF status = Redis.Ok THEN
  pending.start := 0; pending.count := written
END
```

```oberon
PROCEDURE Get*(VAR c: Client; key: ARRAY OF BYTE; start, count: INTEGER;
               VAR dst: ARRAY OF BYTE; VAR used, id: INTEGER): INTEGER;
PROCEDURE Feed*(VAR c: Client; src: ARRAY OF BYTE; start, count: INTEGER;
                VAR consumed: INTEGER; VAR reply: Event): INTEGER;
PROCEDURE Finish*(VAR c: Client; VAR firstUnresolved: INTEGER): INTEGER;
```

Add a Command encoder with array count and length-delimited bulk arguments.
Expose BeginArray, EndArray, Integer, BulkStart, BytesPart, BulkEnd, Null,
Simple and ServerError. Every event includes the current request ID. Emit
one event per call. Data spans use absolute input offsets and expire on
scratch reuse. Copy retained bytes explicitly via Arena.Keep.

## Bounds, ordering and recovery

- Limit outstanding IDs, nesting depth, array elements, line length, bulk
  length and bytes decoded per reply. Validate signed decimal lengths
  before arithmetic. Only a permitted null marker may be negative.
- On no packet space or a full queue leave bytes, count and request IDs
  unchanged. After submission the caller owns unsent bytes until transferred.
  A short TCP write advances only by n. Never re-encode the submitted packet.
- Match complete top-level replies in FIFO order. A server error consumes
  one slot. A malformed frame or partial EOF invalidates the connection
  and reports all unresolved requests. Do not retry a possibly executed
  mutation. A cancelled sent request still occupies a discard slot.
- No implicit remote endpoints. Use Net.IP and Net.TCP for isolated loopback.
  Reviewed TLS and authentication remain separate integration requirements.

## Acceptance sequence

- [ ] Compare GET with binary key 41 00 42 against an exact two-element
  command containing a three-byte second argument.
- [ ] Split this reply stream at every byte and feed it one byte at a time:
  ```text
  $3\r\nabc\r\n$-1\r\n$0\r\n\r\n-ERR failed\r\n:42\r\n
  ```
  Expect five IDs in order, with null distinct from empty and the last
  integer still delivered after the error.
- [ ] Cap the queue at two. Refuse the third request, drain one reply,
  reissue the third, and cancel the second without shifting the third ID.
- [ ] Check truncated payload, missing CRLF, nested arrays above depth,
  oversized length and EOF after a partial mutation reply.
- [ ] Repeat through real loopback with delayed sends and fixed-size rings.

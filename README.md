# Redis for Oberon

Redis provides bounded, binary-safe RESP2 GET and generic command encoders and an
incremental reply decoder with FIFO request IDs. It does not open connections or implement RESP3.

## Getting started

```sh
curl -fsSL https://get.gritpack.org/install/gritpack | sh
export PATH="$HOME/.frogfish/gritpack/bin:$PATH"
gritpack install oberon
oberon new demo
cd demo
gritpack add @oberon/redis '=0.1.0'
gritpack add @oberon/stdlib '=1.0.0'
```

Put this in `src/main.ob`:

```oberon
(* SPDX-FileCopyrightText: Copyright (C) Alexander R. Croft *)
(* SPDX-License-Identifier: MIT *)
MODULE Main;
IMPORT R := Redis, IO, Console := IO.Console, Text;
PROCEDURE main(): INTEGER;
VAR state: R.State; queue: ARRAY 2 OF R.Slot; stack: ARRAY 2 OF INTEGER;
    line: ARRAY 16 OF BYTE; data: ARRAY 11 OF BYTE; request: ARRAY 32 OF BYTE;
    command: ARRAY 12 OF CHAR; offsets, lengths: ARRAY 2 OF INTEGER;
    reply: ARRAY 5 OF BYTE; event: R.View; used, id, consumed, i: INTEGER;
BEGIN
  ASSERT(R.InitWith(state, queue, stack, line, 16, 8, 64));
  command := "INCRcounter";
  FOR i := 0 TO 10 DO data[i] := ORD(command[i]) END;
  offsets[0] := 0; lengths[0] := 4; offsets[1] := 4; lengths[1] := 7;
  ASSERT(R.CommandWith(state, queue, data, offsets, lengths, 2, request, used, id) = R.Ok);
  (* A local reply fixture; the application owns transport and timing. *)
  reply[0] := 58; reply[1] := 52; reply[2] := 50; reply[3] := 13; reply[4] := 10;
  ASSERT(R.FeedWith(state, queue, stack, line, reply, 0, 5, consumed, event) = R.Ok);
  ASSERT((consumed = 5) & (event.kind = R.Integer) & (event.id = id));
  ASSERT(Console.PrintLine(Text.FromInt(event.value)) = IO.Ok)
RETURN 0 END main;
END Main.
```

`oberon run` prints:

```text
42
```

## Reference

`State`, `Slot`, and `View` support caller-owned storage. `InitWith(state, queue,
stack, line, bulkLimit, elementLimit, byteLimit)` selects the queue capacity,
nesting depth and maximum line bytes from array lengths and sets nonnegative
policy budgets. Failure returns FALSE without changing state. Retain the same
arrays and their contents for the lifetime of the state; equal-length
replacement arrays cannot be identified. Source, queue, stack, line and output
storage must be disjoint. Writable scalar outputs must be separate from arrays.

`GetWith(state, queue, key, start, count, dst, used, id)` encodes a binary GET.
`CommandWith(state, queue, data, offsets, lengths, count, dst, used, id)` encodes
an array of binary slices. Both preflight the complete request, policy and FIFO
slot before writing. On failure the destination, `used` and `id` are unchanged.
`Full` reports queue exhaustion, `InvalidInput` rejects invalid ranges or bulk
and element limits, and `NoSpace` reports a destination or wire-byte budget too
small. GET is two elements and its verb is a three-byte bulk value, so its
policy requires at least two elements and three bytes per bulk. The per-command
byte budget counts the entire RESP wire request including delimiters.

`CancelWith(state, queue, id)` marks an outstanding request for discard without
shifting later IDs. `FeedWith(state, queue, stack, line, src, start, count,
consumed, event)` consumes input and returns at most one `View`. `BytesPart`
points into the current input; `Simple` and `ServerError` bytes occupy
`line[0..event.count)` until the next `FeedWith` call. Copy bytes before the
caller reuses their storage. A mismatched queue, stack or line length returns
`InvalidInput`, sets consumed to zero and leaves state and event unchanged.
Same-sized replacement storage is a caller error and cannot be detected.

Events distinguish `BeginArray`, `EndArray`, `Integer`, `BulkStart`, `BytesPart`,
`BulkEnd`, `Null`, `Simple`, and `ServerError`. Each bears the FIFO request ID.
`NeedInput` asks for more bytes; `Corrupt` is terminal, including a malformed
frame, a line that exceeds its array or a reply policy violation. The reply
byte budget counts the entire reply including framing, independently for each
request. `FinishWith(state, queue, firstUnresolved)` closes the pipeline and
returns `Corrupt` with the first unresolved ID, or `Ok` if none remain; a wrong
queue length returns `InvalidInput` without closing. Before `FinishWith`, call
`FeedWith` with zero input to drain pending `EndArray` and `BulkEnd` events.
Do not automatically retry a command that may already have executed.

`Client`, `Event`, `Init`, `Get`, `Command`, `Cancel`, `Feed`, and `Finish` are
the compatibility API. They use the original fixed capacities and copy simple
and error text into `Event.text`. `Closed` means an already invalidated client.
The newer caller-storage API avoids those fixed per-client limits.

Integer replies accept decimal digits with an optional `+` or `-` sign and must
fit signed 64-bit range; a sign alone is invalid. Array and bulk lengths use
unsigned decimal digits or exactly `-1` for null; signed positive lengths,
other negative lengths, and overflow are invalid.

## Limits

The caller-storage API uses the supplied queue, stack and line capacities and
caller-selected bulk, element and per-message byte budgets. Legacy `Client`
keeps its compatibility limits: 16 queued requests, depth 8, 256 line bytes,
1,048,576 bytes per bulk, 4,096 elements and 2,097,152 wire bytes per message.
See [LIMITS.md](LIMITS.md) for the format and representation bounds. Both APIs
use fixed caller or client storage without heap allocation. The benchmark
threshold is provisional until measured.

## Running the tests

```sh
git clone https://github.com/frogfishio/oberon-redis
cd oberon-redis
gritpack sync
oberon run --member tests
```

Success exits zero without output.

## Learn more

[RESP specification](https://redis.io/docs/latest/develop/reference/protocol-spec/)
and [oberonlang.org](https://oberonlang.org).

## Licence

MIT, copyright Alexander R. Croft, published by Frogfish LLC; see [LICENSE](LICENSE).

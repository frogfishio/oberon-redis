# Limits

## legacy-capacities
- Value: 16, 8, 256, 1048576, 4096, 2097152
- Why: The original `Client` and `Event` use a 16-slot queue, eight nesting levels and 256-byte copied line text, with fixed bulk, element and wire-byte budgets of 1048576, 4096 and 2097152. These values preserve the existing compatibility interface. `State` and `View` use caller-selected arrays and budgets instead.
- At the limit: A full legacy queue returns Full, an overlong reply or exceeded reply policy becomes sticky Corrupt, and a command that cannot fit its wire budget returns NoSpace. The new API enforces its own caller-supplied bounds.

## integer-representation
- Value: 9223372036854775807, 922337203685477580, 10, 7, 8
- Why: RESP integers are parsed into signed 64-bit INTEGER values. Decimal accumulation uses base 10 and the negative range. Before multiplying, it checks the threshold negative 922337203685477580 and the last digit, admitting the signed minimum without overflow. The positive magnitude of that threshold is 922337203685477580. Request IDs must also remain representable and are not wrapped.
- At the limit: Both signed endpoints are accepted; an out-of-range integer makes the stream Corrupt. When the next ID reaches the signed maximum, admission returns Full without changing the packet or queue.

## resp-framing
- Value: 2, 3, 5, 18
- Why: RESP2 arrays and bulk strings use a prefix, decimal count and CR LF delimiters. GET has two bulk elements, and its verb occupies three bytes; its fixed framing and verb consume 18 bytes in addition to the key and the key-length digits. Each additional command bulk contributes five framing bytes plus its length digits and data. These values come from the [RESP specification](https://redis.io/docs/latest/develop/reference/protocol-spec/).
- At the limit: The caller-selected per-message wire budget includes all delimiters and lengths. A command that exceeds it returns NoSpace before publishing a packet or ID; a reply that exceeds it is Corrupt before any event beyond the budget is emitted.

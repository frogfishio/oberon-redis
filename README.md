# @oberon/redis

A Redis client. Plain calls for the common commands, one general call for all others,
and pipelines. Every call has a deadline, and a failure says what it was.

It has **not been run against a real Redis server**. It was tested against a scripted
server and a second reader of the protocol, written apart from it. See
[What was checked](#what-was-checked).

```oberon
MODULE Main;
(* Count the visits to a page and list the latest visitors. It wants a Redis server
   on this machine, and says so if there is none. *)
IMPORT Redis, C := IO.Console, IO, Text;

PROCEDURE Visit(VAR db: Redis.Client; name: STRING): INTEGER;
VAR cmd: Redis.Command; reply: Redis.Reply; visits, status: INTEGER;
BEGIN
  status := Redis.Increment(db, "demo:visits", 1, visits);
  IF status = Redis.Ok THEN status := Redis.SetFor(db, "demo:last", name, 3600) END;
  IF status = Redis.Ok THEN
    Redis.Start(cmd, "LPUSH"); Redis.Add(cmd, "demo:names"); Redis.Add(cmd, name);
    status := Redis.Call(db, cmd, reply)
  END;
  IF status = Redis.Ok THEN
    ASSERT(C.PrintLine(name + " is visit " + Text.FromInt(visits)) = IO.Ok)
  END
RETURN status
END Visit;

PROCEDURE Latest(VAR db: Redis.Client): INTEGER;
VAR cmd: Redis.Command; names: Redis.Reply; name: STRING; i, status: INTEGER;
BEGIN
  Redis.Start(cmd, "LRANGE"); Redis.Add(cmd, "demo:names"); Redis.AddInt(cmd, 0); Redis.AddInt(cmd, 9);
  status := Redis.Call(db, cmd, names);
  FOR i := 0 TO Redis.Count(names) - 1 DO
    IF status = Redis.Ok THEN status := Redis.TextAt(names, i, name) END;
    IF status = Redis.Ok THEN ASSERT(C.PrintLine("seen: " + name) = IO.Ok) END
  END
RETURN status
END Latest;

PROCEDURE main(): INTEGER;
VAR db: Redis.Client; last: STRING; status: INTEGER;
BEGIN
  DEFER Redis.Close(db);
  status := Redis.Connect(db, "127.0.0.1", 6379);   (* without TLS *)
  IF status = Redis.Ok THEN status := Visit(db, "Ada") END;
  IF status = Redis.Ok THEN status := Latest(db) END;
  IF status = Redis.Ok THEN status := Redis.Get(db, "demo:last", last) END;
  IF status = Redis.Ok THEN ASSERT(C.PrintLine("last: " + last) = IO.Ok)
  ELSE ASSERT(C.PrintLine(Redis.Explain(db, status)) = IO.Ok)
  END;
  RETURN 0
END main;
END Main.
```

Without `options.tls` nothing is encrypted, which is right for a server on this machine. For any other see [TLS](#tls).

Every value is data. Spaces, quotes and line ends in a key or value cannot change the
command. A client is closed with `Close`. Commands and replies are plain values: copy
them, keep them, never close them.

## Install

The commands below use a Unix shell. Gritpack shows you the [Oberon](https://oberonlang.org) compiler licence and asks you to accept it.

```sh
curl -fsSL https://get.gritpack.org/install/gritpack | sh
export PATH="$HOME/.frogfish/gritpack/bin:$PATH"
gritpack install oberon
oberon new demo
cd demo
gritpack add @oberon/redis 1.0.0
gritpack add @oberon/stdlib 1.0.0
```

Then put the program above in `src/main.ob` and run it with `oberon run`.

On Linux add `--crt -l c` to `oberon build`, since the random numbers come from the C library there. macOS needs no such flag.

## Connecting

```oberon
PROCEDURE Connect*(VAR db: Client; address: STRING; port: INTEGER): INTEGER;
PROCEDURE ConnectWith*(VAR db: Client; address: STRING; port: INTEGER; options: Options): INTEGER;
PROCEDURE Defaults*(VAR options: Options);
PROCEDURE Close*(VAR db: Client);
```

`address` is a numeric IPv4 or IPv6 address or a host name, see [Host names](#host-names).
`Close` does nothing to a client that is not connected, so
`DEFER Redis.Close(db)` can come first. Copies of a Client are the same connection, and
once it is closed all of them give `Closed`.

| Option | Default | Meaning |
|---|---:|---|
| timeoutMillis | 5000 | For each call. A longer transfer goes on as long as `leastRate` moves in each such time. Looking up the name, connecting and logging in share one, which never gets longer |
| leastRate | 1024 | Bytes a second, on average over the time above |
| longestMillis | Unlimited | The call ends after this long, whatever moves. Connecting and logging in too |
| nameServers | empty | Numeric addresses with spaces between, for looking up names. Empty: those of the system |
| password, user | empty | Log in with AUTH. No login if the password is empty |
| database | 0 | Chosen with SELECT |
| tls | FALSE | Speak through TLS 1.3, see [TLS](#tls) |
| roots | those of the system | With tls: whom to trust, for a server with a certificate of your own. Load the file straight into it, see [TLS](#tls) |
| allowPlainPassword | FALSE | Allow a password to leave this machine unencrypted |
| maxReplyBytes | 67108864 | One reply, framing included |
| maxElements | 1048576 | Elements of all arrays in one reply |
| maxSendBytes | 67108864 | Commands queued and not yet sent, framing included |

**A large value on a slow line** may take its time. Only bytes that a size limit counts can
extend a call, so a server that sends a byte now and then does not hold it. A server that
falls silent is noticed after less than twice `timeoutMillis`. The longest call follows from
`maxSendBytes` and `maxReplyBytes` divided by `leastRate`: with the defaults, 18 hours each way.
**You must be back within 5 s? `options.longestMillis := 5000`**. Connecting, TLS and the
login are never extended.

After a large value has gone out over a slow line, its last bytes, up to 4 MB on Linux, still
wait in the system, and nothing moves that the client could count. Choose a larger
`timeoutMillis` for that.

No byte limit can be over 2147483647. Arrays can be nested 32 deep. The reason for each number is in [LIMITS.md](LIMITS.md).

**Passwords.** Without `tls` anyone on the way can read and change what is sent.
Unless `tls` or `allowPlainPassword` is set, a password for an address other than 127.0.0.0/8 or ::1
gives `PlainText` before it is sent. That holds for ConnectWith and for these commands, in
any letter case:

- `AUTH`.
- `CONFIG SET` with `requirepass`, `masterauth`, `primaryauth`, `tls-key-file-pass` or
  `tls-client-key-file-pass`, in any of its pairs.
- `ACL SETUSER`, always.
- `MIGRATE` with `AUTH` or `AUTH2`.

The client cannot recognize a secret anywhere else: in a key or value, in a script, or in a
command that is not in this list, such as those of Sentinel or of a module. Passwords are
not wiped from memory.

## TLS

```text
options.tls := TRUE; options.password := password;
status := Redis.ConnectWith(db, "cache.example.org", 6380, options);
```

Nothing is sent before the server has shown a valid certificate for the name or the numeric address that you gave. If it
cannot, the status is `NotSecure`, and `Explain` says why:

```text
The connection to the server could not be protected. The certificate for 127.0.0.1 is not valid for localhost.
```

**A server with a certificate of your own:** load the file of your authority straight into `options.roots`.

```text
status := Certificates.LoadFile("/etc/app/root.pem", options.roots, errorAt);
```

`Certificates` belongs to `@oberon/tls`, which your program must then name itself: run `gritpack add @oberon/tls 1.0.0` and write
`IMPORT Redis, Certificates := TLS.Certificates;`. Without that line of Gritpack the compiler does not find the module.

If the file is missing or damaged, nobody is trusted, and never the system's authorities in place of yours.
Connecting then gives `NotSecure` before anything is tried, and `Explain` says why, also if your program did not look at `status`. Do not load into another variable and
copy it only after success: then the system's stay. `roots` alone does not switch TLS on: without `options.tls := TRUE` the connection is plain,
and the file is not mentioned.

The server must be set up for TLS on
that port. A server that speaks only TLS 1.2 cannot be used, there are no client certificates, so it needs
`tls-auth-clients no`, and whether a certificate was revoked is not checked. The README of `@oberon/tls` says more.

## Host names

A name is looked up with `@oberon/dns`: first in `/etc/hosts`, then at the name servers of the
system. If `nameServers` is set, such as to `"192.0.2.53 [2001:db8::53]:53"`, only those are
asked. Numeric addresses and `localhost` never ask a name server. `localhost` means 127.0.0.1
and then ::1.

- The addresses are tried in turn, IPv4 first, until one takes the connection. After that no
  other is tried, whatever the server then says, so no password goes to two servers.
- The lookup, all attempts and the login share the one deadline. The lookup gets at most half
  of it, and 10 seconds at most. An address that does not answer gets an equal share of what is
  left, but at least half a second. A name server that is silent about IPv6 costs a quarter of
  a second. A failed lookup is `NoHost`, no connection is `CannotOpen`, and `Timeout`, `Denied`
  or `Lost` come from the login.
- Without `tls` the rule for passwords follows each address, not the name. With a password that may not leave
  this machine, only the loopback addresses of a name are tried. `PlainText` means that it has
  none.
- Plain DNS can be forged. Only with `tls` a name is a proof of who answers.

## Everyday commands

```oberon
PROCEDURE Set*(VAR db: Client; key, value: STRING): INTEGER;
PROCEDURE SetFor*(VAR db: Client; key, value: STRING; seconds: INTEGER): INTEGER;
PROCEDURE Get*(VAR db: Client; key: STRING; VAR value: STRING): INTEGER;
PROCEDURE SetBytes*(VAR db: Client; key: STRING; value: BYTES): INTEGER;
PROCEDURE GetBytes*(VAR db: Client; key: STRING; VAR value: BYTES): INTEGER;
PROCEDURE Delete*(VAR db: Client; key: STRING): INTEGER;
PROCEDURE Exists*(VAR db: Client; key: STRING; VAR found: BOOLEAN): INTEGER;
PROCEDURE Increment*(VAR db: Client; key: STRING; by: INTEGER; VAR value: INTEGER): INTEGER;
PROCEDURE Expire*(VAR db: Client; key: STRING; seconds: INTEGER): INTEGER;
```

- Get, Delete and Expire give `NotFound` for a key that is not there. An empty value is a value.
- SetFor stores the value and its lifetime in one step. Set removes an earlier lifetime.
- SetFor and Expire want at least one second. Redis itself would delete the key at zero.
- After `MULTI` the server only queues commands, so these calls give `InvalidState`. The
  command is then part of the transaction. Use Call or Queue there.

## Any other command

```oberon
PROCEDURE Start*(VAR cmd: Command; name: STRING);
PROCEDURE Add*(VAR cmd: Command; value: STRING);      (* AddInt, AddBytes *)
PROCEDURE Call*(VAR db: Client; cmd: Command; VAR reply: Reply): INTEGER;
```

The name is one word. Write `CONFIG GET` as `Start(cmd, "CONFIG"); Add(cmd, "GET")`.

```oberon
PROCEDURE Kind*(reply: Reply): INTEGER;       (* Null, Integer, Simple, Bulk, Array or Error *)
PROCEDURE Count*(reply: Reply): INTEGER;      (* 0 for anything but an array *)
PROCEDURE AsText*(reply: Reply; VAR value: STRING): INTEGER;       (* AsInt, AsBytes, AsError *)
PROCEDURE TextAt*(reply: Reply; index: INTEGER; VAR value: STRING): INTEGER;   (* IntAt, BytesAt *)
PROCEDURE Item*(reply: Reply; index: INTEGER; VAR item: Reply): INTEGER;
```

Elements count from zero. `Item` gives an element as a reply of its own, which is how to
read an array inside an array. Take an inner array once with `Item` and then read its elements: each `Item` on the outer
one copies it anew. Nothing is converted: a number that Redis sends as text,
such as a hash field, is read with AsText and `Text.ParseInt`. Null gives `NotFound`.

An error that is the whole answer is the status of the call. Inside an array, as after
`EXEC`, one element can be an Error. Reading it as a value gives `ServerError`,
`WrongType` or `Denied`, and AsError gives its text.

## Pipelines

```oberon
PROCEDURE Queue*(VAR db: Client; cmd: Command): INTEGER;
PROCEDURE Receive*(VAR db: Client; VAR reply: Reply): INTEGER;
PROCEDURE Pending*(db: Client): INTEGER;
PROCEDURE Uncertain*(db: Client): INTEGER;
```

```oberon
FOR i := 1 TO 1000 DO
  Redis.Start(cmd, "SADD"); Redis.Add(cmd, "seen"); Redis.AddInt(cmd, i);
  IF status = Redis.Ok THEN status := Redis.Queue(db, cmd) END
END;
WHILE (status = Redis.Ok) & (Redis.Pending(db) > 0) DO status := Redis.Receive(db, reply) END
```

- The first Receive sends everything that is queued. **Commands that are queued and never
  received are never sent.** Close drops them.
- Each Receive gives the next answer, in order. `ServerError`, `WrongType` and `Denied`
  concern that one command, and the next Receive gives the next answer.
- Until all answers are read, other calls give `InvalidState`.

## When a connection fails

After `Timeout`, `Lost`, `Corrupt`, or `TooLarge` for a reply, the connection is over,
because a late answer could be taken for the answer to another command. Later calls give
`Lost`. Call Connect again on the same variable.

`Uncertain(db)` says how many commands may or may not have run, counted from the first one
without an answer. Those after them did not run. For a single call it is 1 or 0. Ask before
Close and before the next call. The client never sends a command a second time by itself.

If a connection ended while nobody used it, the next call usually notices before it sends
anything, and Uncertain is 0.

## Statuses

`Redis.Explain(db, status)` gives a text for a log, with the server's own words if it sent
some. `Message(db)` gives only those words, at most 1000 characters, with control characters
replaced by question marks. The server may repeat a key or value in them. The client adds
none, and [leaves out passwords](#passwords-in-messages) that it recognizes. `Describe(status)` is a plain sentence. On anything but `Ok`, variables passed for
results keep their values.

| Status | Meaning |
|---|---|
| Ok | It worked. Its value is 0 |
| NotFound | No such key, or null |
| WrongType | The key holds another type, or the reply is of another kind |
| NotText | Not UTF-8. Use the Bytes form |
| ServerError | The server refused the command |
| Denied | NOAUTH, WRONGPASS, NOPERM or any other refused login |
| InvalidState | Answers are waiting, nothing is queued, or a transaction is open |
| Syntax | The command has no name, or a space in its name |
| Unsupported | One of the commands below |
| TooLarge | A command over its limit, which was not sent, or a reply over its limit |
| InvalidRange | An option, a lifetime or an index that makes no sense |
| InvalidAddress | Neither a numeric address nor a host name, or no valid port |
| NoHost | The name could not be looked up. Nothing was connected |
| PlainText | A password would cross the network unencrypted |
| CannotOpen | No address took the connection, or not in time |
| Timeout | No answer before the deadline |
| Lost | The connection broke, now or earlier |
| Corrupt | The answer is not RESP2, or one the command cannot have |
| Closed | Never connected, or closed |
| Busy | The variable already holds a connection |
| NotSecure | TLS failed, and nothing was sent through it. Explain says why |
| NoMemory | The system refused memory for a connection |

When memory runs out while a value is copied, the program traps, as for any STRING or
BYTES in Oberon.

### Passwords in messages

A server may repeat a password in its words, and those often go to a log. `Message` and `Explain` then say only the code of the error:
`ERR (left out: it may repeat a password)`. The status stays the same. Left out are:

- words that hold four characters in a row, or a shorter one whole, of a password that went through this connection, by the login or by a command in
  the list under [Connecting](#connecting);
- after `ACL SETUSER`, words that repeat a rule which the client does not know, because it may be a password without its `>`. So the note can also
  mean that you misspelled a rule;
- the arguments of a command that the server does not know, because it may be a misspelled `AUTH`. Its name is told;
- a line that has only arrived in part. It is not told at all, since its end could be half a password.

Told are:

- three characters in a row of a password, or another form of it, such as a hash;
- the arguments of an unknown command, if a server does not write "with args beginning with" before them as Redis does;
- a password that the client cannot know, for example in a script or in a command of Sentinel, see [Connecting](#connecting);
- the names in the certificate of a server, which `Explain` can show after `NotSecure`.

`AsError` reads your data and leaves nothing out.

## Not supported

These commands give `Unsupported` and are not sent, because their answers would not come
one for each command and at once:

- Subscriptions and streams: SUBSCRIBE, PSUBSCRIBE, SSUBSCRIBE and their opposites, MONITOR,
  SYNC, PSYNC, REPLCONF.
- Blocking: BLPOP, BRPOP, BRPOPLPUSH, BLMOVE, BLMPOP, BZPOPMIN, BZPOPMAX, BZMPOP, WAIT,
  WAITAOF, and XREAD and XREADGROUP with BLOCK.
- HELLO, QUIT and CLIENT REPLY.

A command of a server module that blocks is not recognized. There is no RESP3, TLS 1.2,
cluster redirection (`MOVED` is a ServerError), connection pool or reconnection.

## The protocol alone

`Redis.RESP` reads replies and writes commands in arrays of the caller. It needs no heap and
does no input or output.

```oberon
PROCEDURE Next*(VAR r: Reader; src: ARRAY OF BYTE; VAR rest: Bytes.Range; VAR event: Event): INTEGER;
PROCEDURE Finish*(r: Reader): INTEGER;
PROCEDURE Position*(r: Reader): INTEGER;
PROCEDURE Reset*(VAR r: Reader);
PROCEDURE SetLimits*(VAR r: Reader; limits: Limits): INTEGER;
PROCEDURE Defaults*(VAR limits: Limits);

PROCEDURE BeginCommand*(VAR dst: ARRAY OF BYTE; VAR used: INTEGER; arguments: INTEGER): INTEGER;
PROCEDURE Argument*(VAR dst: ARRAY OF BYTE; VAR used: INTEGER; src: ARRAY OF BYTE; part: Bytes.Range): INTEGER;
PROCEDURE BeginArgument*(VAR dst: ARRAY OF BYTE; VAR used: INTEGER; count: INTEGER): INTEGER;
PROCEDURE EndArgument*(VAR dst: ARRAY OF BYTE; VAR used: INTEGER): INTEGER;
```

```oberon
rest.start := 0; rest.count := received;
REPEAT
  status := RESP.Next(reader, buffer, rest, event);
  IF status = RESP.Ok THEN Use(buffer, event) END
UNTIL status # RESP.Ok
```

`NeedMore` means that everything was used: read more and call again. An event is one
element, or one piece of a string that is cut by the end of the input. `last` marks the
final piece and `done` the end of a whole reply. Any other status is final until Reset, and
Position is then the offset of the byte that could not be accepted: `Corrupt`, `TooLarge`,
or `Unsupported` for a RESP3 type. Finish gives `Truncated` if the input ended inside a
reply. The writer calls append to the first `used` bytes, or change nothing and give
`NoSpace`, `TooLarge` or `InvalidRange`.

## What was checked

On macOS arm64 and Linux x86-64 with Oberon 1.2.0 and 1.3.1, in debug and optimized builds, the codec also without a heap:

- About 500 inputs, valid, damaged and at their limits, gave the same elements, status and
  offset as `tests/resp/src/Oracle.ob`, a second reader that shares no code. Each was cut in two at every
  byte and also read one byte at a time.
- 137 replies written by the tests, nested ones included, came back right through one pipeline.
- A scripted server on 127.0.0.1, a second process written in Oberon, answered slowly, in
  pieces, wrongly, too much, or not at all, and closed at every byte of a reply.
- A scripted name server gave several addresses, dead ones first, loopback and others mixed, or
  no answer. 127.0.0.2 stood for an address that hangs.
- In place of `Net.TCP`, a stand-in that sent without a pause and took everything at once did not hold a call beyond `longestMillis`.
  Another one held only 65,536 bytes: commands and answers of 200,000 bytes passed each other, what never left whole was reported so, and a
  value that it took slowly, longer than `timeoutMillis`, went through. A clock of the test counted that time.
- On Linux alone, a real connection that took no more: the time ran out, the server hung up, or both sides sent at once. A server that
  read megabytes slowly got all of them.
- Through `openssl s_server` a login and a value of 430,000 bytes went both ways. With an unknown certificate, or one for
  another name, the server heard nothing.

Not checked: a real Redis server or a compatible one, other systems, a network between two
machines, a real name server, and `NoMemory`.

[examples/visits](examples/visits/src/Main.ob) is the program at the top, but it takes the address of the server
as its argument and asks for one if there is none:

```sh
oberon build --member examples/visits -o build/visits
build/visits 127.0.0.1
```

## Running the tests

```sh
git clone https://github.com/frogfishio/oberon-redis.git
cd oberon-redis
gritpack sync
oberon run --member tests
oberon run --member tests/resp
```

Exit status 0 means that every test that was tried passed. A failure names the line that failed. `tests` can also end with 3: then the
system holds more bytes that nobody reads than the tests may send, and nothing was tested. On macOS it leaves out what needs megabytes
that nobody reads. It says `LEFT OUT` then, and `tests/endless` checks the same with a stand-in.

On Linux build each program first, for example
`oberon build --member tests --crt -l c -o build/client`, and then run it.

The test over TLS needs OpenSSL 3 or later. The `openssl` of macOS is LibreSSL and will not do. The script looks in your `PATH` and where
Homebrew puts it, and `OPENSSL=/path/to/openssl` before `sh` names another one:

```sh
oberon build --member tests/tls -o build/tls
sh tests/tls/judge.sh "$PWD/build/tls" "$(mktemp -d)"
```

`tests/endless` needs stand-ins for `Net.TCP` and `Time`, which take the place of files of the standard library. This script puts them there in a copy
of the workspace, and builds and runs the test. On Linux add `--crt -l c` behind it:

```sh
sh tests/endless/run.sh
```

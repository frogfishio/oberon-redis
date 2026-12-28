# Changelog

## 1.0.0

The first release.

- `Redis` has plain calls for common commands, one general call for all others, and pipelines. Replies are plain values. Every call has a deadline.
- A large value on a slow line has time: a call goes on as long as `leastRate` moves. `longestMillis` is a hard end, if you need one.
- Host names are looked up, and their addresses are tried in turn.
- TLS 1.3 with the option `tls`, to a server that proves its name. Your own authority or those of the system: if yours cannot be loaded, nobody
  is trusted, and never the system's in its place.
- `Redis.RESP` reads replies and writes commands without a heap and without a connection.
- `Message` and `Explain` leave out a password that the client recognizes, if the server repeats it.

#!/bin/sh
# relay.sh OPENSSL PORT PROGRAM: `openssl s_server` for one connection, with PROGRAM serve behind it
back=back.$2; rm -f "$back"; mkfifo "$back" || exit 1
"$1" s_server -accept "127.0.0.1:$2" -naccept 1 -quiet -tls1_3 -cert cert.pem -key key.pem <"$back" 2>/dev/null | "$3" serve >"$back"
rm -f "$back"

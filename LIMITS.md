# Limits

What a program meets is in the README under "Connecting". This page gives the reason for each number that stands in the code.

## fixed-by-the-standard
- Value: 65535, 3, 2
- Why: ports have 16 bits. In RESP every line and every string ends with two bytes, CR and LF, and one byte before a line says what follows.
- At the limit: a wrong port gives `InvalidAddress`. A reply that breaks the rules gives `Corrupt`.

## sizes-of-redis
- Value: 2147483647, 1048576, 536870912
- Why: these are the limits of Redis itself: 1,048,576 arguments in one command, and 512 MiB for one argument. No limit of a reply can be set above 2,147,483,647 bytes, so that all sums of lengths fit.
- At the limit: a command over them gives `TooLarge` and is not sent. An option over them gives `InvalidRange`.

## usual-sizes
- Value: 67108864, 1048576, 65536
- Why: a reply of 64 MiB with a million elements is far more than one call should fetch, and stops a wrong command, such as KEYS on a large database, before it fills the memory. An error or a simple string is one line, and 64 KiB are plenty.
- At the limit: `TooLarge`. For a reply the connection is over then, because the rest of it would still be on its way. Set `maxReplyBytes`, `maxElements` and `maxSendBytes` as you need them.

## depth
- Value: 32
- Why: replies of Redis are nested three or four deep. The reader keeps a counter for each open array in its own record, without a heap, so their number is fixed.
- At the limit: the reply gives `TooLarge`, and the connection is over.

## usual-times
- Value: 5000, 1024, 1000
- Why: these are only the usual options. Redis answers in less than a millisecond, so five seconds without an answer mean that something is wrong. 1,024 bytes a second is slower than any line in use and stops a server that sends a byte now and then. The factor 1,000 turns seconds into milliseconds.
- At the limit: `Timeout`. Set `timeoutMillis`, `leastRate` and `longestMillis` as you need them.

## sum-in-a-number
- Value: 1000000000
- Why: `leastRate` times `timeoutMillis` must fit a number. A gigabyte a second is faster than this client.
- At the limit: a larger `leastRate` gives `InvalidRange`.

## message-of-the-server
- Value: 1000
- Why: an error of Redis is one sentence. A thousand characters keep all of it, and a server that sends more cannot fill a log.
- At the limit: the rest is left out of `Message` and `Explain`.

## words-of-commands
- Value: 32, 16, 6, 2
- Why: to know which commands do not answer once, or carry a password, the client looks at names. The longest name that it knows has 24 characters, the longest first word of an error 9. The options of MIGRATE begin at the sixth argument, and the rules of ACL SETUSER at the third, behind two that are none.
- At the limit: a longer name is none that it knows, and the command is sent as it is. A longer first word of an error is no code, and is left out with the rest if the words repeat a password.

## repeated-passwords
- Value: 4, 1000, 4000, 4096, 16
- Why: a server may repeat a password, cut short or whole, in the words of an error, and those go to a log. Three characters in a row are often chance, four seldom are. A thousand passwords are more than one connection sees. No more than the first 4,000 bytes of the words can be shown, so only those are compared. Their runs of four characters go into a table of 4,096 places first, and then each password is passed over once. So the time grows with the length of the words and of the passwords together. longestMillis does not count it. Measured with Oberon 1.2.0 on a busy Mac, optimized: 10,000 errors of 80 characters took 0.45 s without a password, 0.5 s with one of 20 characters and 0.9 s with one of 2,000. In ordinary words hardly ever more than eight different runs share a place of the table.
- At the limit: a server can still show three characters of a password in a row. After more than a thousand different passwords on one connection the words of the server are always left out. So are words of which more than 16 different runs share one place of the table, since they are made for that. A word in ACL SETUSER that is no rule the client knows may be a password without its `>`: an error that repeats it, for example because a rule is misspelled or newer than this library, keeps only its code and its status, and does not say which word was wrong. The word counts as a password until the connection is closed, so later errors that repeat it lose their words too: after `ACL SETUSER bob o` every error with the letter o does. A new connection and the right spelling help. A password that begins with one of `+ - ~ % & (` and lacks its `>` is taken for a rule, and told. A password with a line end in it is compared as it is. A server that repeats it writes blanks instead, and then only its pieces of four characters without a line end are found. Redis repeats the arguments of a command that it does not know, behind the words "with args beginning with". If `AUTH` is misspelled, a password is among them, and nobody can tell which one it is: `Message` and `Explain` name the unknown command and leave its arguments out. A server that words this differently is not noticed, and then only the passwords in the login and in the commands that README lists are left out.

## short-pieces
- Value: 32, 20, 3
- Why: the line before an argument is a sign, a number of at most 20 digits, a CR and an LF. Places inside a reply are kept as four bytes each.
- At the limit: there is none to meet.

## pieces
- Value: 16384, 4096
- Why: bytes are read in pieces of 16 KiB, as much as one record of TLS can hold, and replies are taken apart in pieces of 4 KiB.
- At the limit: the next piece follows.

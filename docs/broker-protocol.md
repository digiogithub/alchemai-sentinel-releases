---
title: Secrets broker protocol
updated: 2026-12-22
---

# Secrets broker protocol

How a request travels from the broker to the phone and back. Decisions:
[[ADR-009-secrets-broker-with-agentd-transport]], [[ADR-010-device-key-approvals]].
Requirements: SEN-SP-0002. Reference code: `internal/stepup`. Shared vectors:
`internal/stepup/testdata/vectors.json` and `display-vectors.json` beside it.

## Rule that shapes everything

**Nobody re-encodes the request.** The broker creates the bytes, signs them and
keeps them. The phone verifies the broker signature over the bytes it received,
shows what they say, and signs the same bytes. The broker checks the approval
against its own copy. Couriers (the `sentinel` client, agentd, the relay) carry
opaque data.

## Request

Compact JSON, UTF-8, fields in the order of `stepup.Request`, at most 64 KiB.
All fields are always present. All base64 is base64url without padding.

| Field | Meaning |
|---|---|
| `v` | 2 |
| `id` | 24 lowercase hex characters |
| `host` | host label set by root |
| `broker` | key id of the broker |
| `kind` | `run` (exact argv), `window` (a profile), `export` (hands the value out) |
| `project`, `profile` | names |
| `effect` | `read`, `modify`, `destroy`; a window is never `destroy` |
| `secrets` | names, never values |
| `argv`, `cwd`, `user` | exactly what runs, where, as whom |
| `scripts` | `[{path, sha256, text}]`: the pinned script, see below |
| `allows` | `[{effect, command, dirs, open}]`: what a window lets run, see below; `[]` for the other kinds |
| `ttl_s` | grant duration in seconds, counted from the approval |
| `uses` | runs allowed; 0 for a window |
| `declared` | `{session, reason}`: caller text, untrusted, shown as declared |
| `nonce` | 32 random bytes |
| `created`, `expires` | RFC 3339, UTC, whole seconds; `expires` is the last moment an approval is accepted |

### `scripts`

```json
"scripts":[{"path":"/srv/demo/x.sh","sha256":"<64 lowercase hex>","text":"#!/bin/sh\necho hi\n"}]
```

`text` is the whole content of the script, taken from the bytes that the broker
pinned, when it is valid UTF-8 and at most 16 KiB (16,384 bytes of UTF-8).
Otherwise it is `""`; it is never cut. Control and other special characters are
in it unchanged: how to draw them is the card's task (Display rule, below).

A request is refused when `text` is not empty and it is longer than 16 KiB or
the SHA-256 of its UTF-8 bytes is not `sha256`.

### `allows`

```json
"allows":[{"effect":"read","command":"/usr/bin/aws ecs list-tasks [--json] [--cluster=~\"prod|test\"] ~\"[a-z]+\"","dirs":["/srv/web"],"open":false}]
```

One object for each command that the profile describes, in the profile's order.
The broker builds them from the profile it has in force; nothing comes from the
client. Destructive ones are left out, because a window never runs them. A
command line that matches an entry shown and a destructive one too does not run.

- `effect`: `read` or `modify`. The request's `effect` is the worst of them.
- `dirs`: the working directories allowed, at least one, clean and absolute.
- `open`: true when the program is known to run code or configuration from the
  working directory (`git`, `docker`, `make`), or cannot be examined. The
  command then does not say all that may run.
- `command`: one line of printable ASCII (U+0020 to U+007E), never empty. Its
  tokens are separated by one space:

| Token | Meaning |
|---|---|
| `/usr/bin/aws`, `ecs`, `"two words"` | the program, then words that must follow it, in this order. Quoted when they have anything but ASCII letters, digits and `_./:@%+,=-` |
| `[--json]` | a flag that may be given |
| `[--cluster=~"prod\|test"]` | an option that may be given; its whole value must match the expression |
| `~"[a-z]+"` | an operand that must be given; all of it must match |
| `[~"[a-z]+"]` | an operand that may be left out |

(In the table `\|` stands for a plain `|`.) Expressions are Go regular
expressions. Inside quotes, a quote is written twice and nothing else is escaped.
Flags and options may come in any order and between operands, each once, and a
value may follow `=` or be the next argument. Everything not described is
refused. The text can be read back into the profile's entry, so two entries that
accept different commands never have the same text; a fuzz test checks it.

A request that would be larger than 64 KiB is refused with `policy`. Nothing is
left out to make it fit: a profile that is too long has to be split.

## What the card must show

For the app's team. The owner signs what the card shows, so a card that cannot
show something must say so.

**Before showing.** Verify the broker's signature, decode strictly (Canonical
check), and apply every condition of the sections `scripts` and `allows` and of
`Request.Validate` in `internal/stepup`. When one fails, show no approve button.
The vectors with `reject: true` cover them.

**Always:** host, kind, effect, project, secrets, execution user, duration, and
`declared` labelled as the caller's own words, never as a fact.

**`run`:** `argv` with one argument per line, not joined by spaces, and `cwd`.
For a script, its path, the first 16 digits of `sha256`, the number of lines of
`text` and all of `text`. When `text` is `""`, a warning in its place:

> Script text not shown. You are approving content you cannot read here.

How long, for every `run` with `uses` 1, in these words:

> May run **once, at any time until 07:30** (in 8 h). It is stopped then if it is
> still running.

- The time is the phone's clock plus `ttl_s`, kept up to date while the card is
  open, because the broker starts to count when the approval arrives. Add the
  date when it is not today.
- Do not write "runs now". The request does not say whether the caller will use
  it at once or keeps it (`sentinel run --hold`), and the broker accepts both.
- With `uses` n > 1: "May run up to n times until ...".
- When `effect` is `destroy`, say so beside this sentence: "Destroys something.
  May run once, at any time until 07:30". When `ttl_s` is more than 3600, add:
  "Files that the command names can change until then."

**`window`:** the profile's name, and for each entry of `allows` its effect,
`command` and `dirs`. When `open` is true, a warning on that entry:

> Can run code or configuration from its working directory, which is not shown
> here.

**Rules for all text**

1. Draw every string with the Display rule, in a monospaced font without
   ligatures, left to right, and with no markup, links or shortening. Keep every
   space. Wrap long lines; do not make them scroll sideways, and mark a wrapped
   line so that it does not look like a new one.
2. Never cut or fold anything without a visible "N more". Do not offer to approve
   until the end of the script or of the list has been on screen.
3. Compute digests over the received text, never over what is drawn.

**Display rule.** Reference: `stepup.Display`; cases: `display-vectors.json`. For
each code point, the first line that applies:

| Code point | Drawn as |
|---|---|
| U+000A, in a script's `text` only | a new line |
| U+0009 | `→` (U+2192) and three spaces |
| `<` directly followed by `U+` | `<U+003C>` |
| U+0020 to U+007E; U+00C0 to U+00FF without U+00D7 and U+00F7; U+00A1, U+00AA, U+00BA, U+00BF | itself |
| any other | `<U+XXXX>`: at least four uppercase hexadecimal digits; a run of n > 1 equal code points is `<U+XXXX*n>`, with n in decimal |

It covers control characters, carriage returns, bidirectional and invisible
characters, combining marks and letters of other alphabets that look like Latin
ones. It is a list of what is allowed, so both sides need no Unicode tables. No
two strings are drawn alike.

`sentinel open`, `sentinel profile show` and `sentinel profile check` print
`command` and `dirs` with the same rule, so both screens can be compared.

## Signatures

ES256 (P-256, SHA-256, DER) over:

```
alchemai-sentinel/step-up/v2 LF request LF <request bytes>     broker
alchemai-sentinel/step-up/v2 LF approve LF <request bytes>     device
```

Key id: `k` plus the first 80 bits of SHA-256 of the SPKI DER, in lowercase
base32. It is the format agentd already uses for device keys.

## Envelopes

Broker to phone:

```json
{"v":2,"request":"<b64url request bytes>","broker":"<kid>","sig":"<b64url DER>"}
```

Phone to broker:

```json
{"v":2,"id":"<request id>","decision":"approve","device":"<kid>","sig":"<b64url DER>"}
{"v":2,"id":"<request id>","decision":"deny"}
```

`device` in the envelope is not signed and needs not be: it only selects the
enrolled key to verify with, and a wrong one fails.

A denial needs no signature: a courier can already drop a request, so forging a
denial gains nothing.

The push carries only the reason, host reference and request id. The app fetches
the envelope through agentd.

## Canonical check

The app may re-encode a parsed request to **reject** bytes that differ; it never
signs re-encoded bytes. The encoding is that of Go's `encoding/json` without
HTML escaping: `<`, `>`, `&`, `/` and U+007F stay raw; `"` and `\` are escaped
with a backslash; `\b \f \n \r \t` use the short form; other control characters
and U+2028, U+2029 use lowercase `\u00xx` form. The `escapes` vector pins it, and
the vectors with `reject: true` have valid signatures but must be refused.

## Clocks

The broker decides whether an approval is in time. The phone's check is a help
for the user: past `expires` it offers no approve button, and when `created` is
more than 2 minutes in its future it warns that a clock is wrong.

## Enrolment

1. `sudo sentinel device add` creates an enrolment id and a 32-byte one-time
   code valid for 10 minutes, and shows a QR:
   `agentd://sentinel?v=2&h=<host>&k=<b64url broker SPKI>&i=<id>&c=<b64url code>`.
2. Both sides build the text
   `alchemai-sentinel/step-up/v2 LF enroll LF <id> LF <hex SHA-256 of broker SPKI> LF <hex SHA-256 of device SPKI>`.
3. The app answers with
   `{"v":2,"id":"<id>","decision":"enroll","spki":"<b64url>","name":"<label>","mac":"<b64url HMAC-SHA256(code, text)>","sig":"<b64url DER ES256 over text>","attestation":["<b64url certificate>"]}`.
   It travels as an approval answer does; see "The enrolment courier".
   `attestation` is the Android key attestation chain, or empty.
4. Both screens show the first 16 hex characters of SHA-256 of the text, in
   groups of four. Root types `y` only if they match. The app pins the broker
   key only after its user confirms the same.
5. The broker checks the code, signature and, when present, the attestation: a
   chain that states a software key or no per-use user authentication is
   refused. Without a chain, root is told the hardware is not proven.

### Details of the answer

These do not change the format above. Shared vectors:
`internal/device/testdata/enroll-vectors.json`; reference code:
`internal/device`.

- `<id>` is 24 lowercase hex characters. `h` is percent-encoded UTF-8.
- The HMAC key is the 32 raw bytes of the code, not their base64url text. The
  text has no LF at its end. The device SPKI is the usual 91-byte P-256 form.
- All eight fields are always present; without an attestation send `[]`. Any
  order is accepted. A repeated, unknown or differently cased field is refused,
  and so are base64 padding and line breaks inside base64.
- `name` has 1 to 64 printable characters, with no space at either end. Control,
  bidirectional and joiner characters are refused.
- An enrolment answer may have up to 32 KiB and 10 certificates. The 4 KiB of an
  approval are too few: real chains take 4 to 7 KiB in base64. agentd has to
  carry that size.
- A refused answer leaves the enrolment open, so the app may send a corrected
  one with the same code. After 20 answers that name it, the enrolment ends.
  An accepted answer uses up the code; root then has 10 minutes to confirm.
- Neither the MAC nor the signature covers `name` and `attestation`. A courier
  can change the name or remove the chain. Root can set the name in the
  console, and a removed chain shows as "hardware not proven". The app should
  show whether it sent a chain, so that both screens can be compared.
- A revoked key never comes back. To enrol again, the app makes a new key.

### The enrolment courier

The app cannot reach the broker, root has no agentd session, and agentd serves
only its own user. So the user that runs the agents carries the answer, with the
command that `sentinel device add` prints:

```
sentinel device courier <id>
```

It opens an agentd approval whose envelope is exactly this object, with the
enrolment id:

```json
{"v":2,"enroll":"<id>"}
```

It is not a request: there is nothing to approve in it and it has no signature.
Anybody could send one. What the app must do:

1. Recognise it by the field `enroll`. Refuse it when there is another field,
   another `v`, or an `enroll` that is not 24 lowercase hex characters. An
   envelope with both `enroll` and `request` is refused, not guessed.
2. Answer it only after the user scanned or pasted a QR whose `i` equals
   `enroll`. Until then show "scan the QR on the computer" and no button that
   accepts. The host, the broker key and the code come from the QR only, never
   from this envelope, agentd or the push.
3. Send the answer of step 3 above as the `response` of `approval_answer`, for
   the agentd approval that carried this envelope. To decline, send
   `{"v":2,"id":"<id>","decision":"deny"}`; it ends the courier, and root's
   command goes on waiting until root ends it.
4. Take the approval id as opaque. It is `<id>.<8 hex>`, new each time, because
   agentd does not take an id again for a while. It is not the enrolment id.
5. Expect another envelope with the same `enroll`. When the broker refuses an
   answer, the courier says why on its terminal and asks again, up to 5 times in
   all. The app answers the newest pending one. The approval ends at most 10
   minutes after the courier started; the enrolment may end before.

agentd answers "delivered" when it took the response, not when the broker
accepted it. The app must not say "enrolled" by itself: it shows the comparison
code and asks its user whether the computer shows the same.

Without agentd, `sentinel device courier <id> --answer-from FILE|fd:N|-` takes the
answer from a file, a descriptor or, with `-`, pasted text. The answer is not
secret and the broker trusts no courier, so any way to move it will do.

## Attestation checks

Create the key after reading the QR, because the certificate must carry this
enrolment's challenge:

- `setAttestationChallenge(SHA-256(code))`: the 32 raw bytes of the digest of
  the 32 raw bytes of the code. The code itself must not go there, since
  couriers can read the certificates.
- `PURPOSE_SIGN` only, curve `secp256r1`, digest SHA-256.
- `setUserAuthenticationRequired(true)` and
  `setUserAuthenticationParameters(0, AUTH_BIOMETRIC_STRONG)`. Adding
  `AUTH_DEVICE_CREDENTIAL` or a timeout above 0 makes the broker refuse the key.
- `setInvalidatedByBiometricEnrollment(true)`. The attestation does not state
  it, so the broker cannot check it.
- StrongBox is optional; a key in the TEE is accepted.

Send `KeyStore.getCertificateChain()` as it is: leaf first, root included. The
broker refuses the enrolment unless all of this holds:

| Check | Required |
|---|---|
| Root | has the key of Google's RSA or ECDSA P-384 hardware attestation root |
| Signatures and names | each certificate is signed by the next one |
| Key description (OID 1.3.6.1.4.1.11129.2.1.17) | in the leaf and in no other certificate |
| Validity | intermediates are in their period; factory certificates under the RSA root may have expired, as Google advises; the dates of the leaf are ignored |
| Leaf key | equals `spki` |
| Challenge | equals SHA-256 of the code |
| Security level | TEE or StrongBox, the same for key and attestation, and the one the certificates state |
| `purpose`, hardware list | sign; verify may be there too |
| `algorithm`, `ecCurve`, `keySize`, hardware list | EC, P-256, 256 |
| `userAuthType`, hardware list | exactly 2 (biometric: fingerprint or class 3 face, not told apart) |
| `origin`, hardware list | generated |
| `noAuthRequired`, `authTimeout`, `allowWhileOnBody` | absent from both lists |

The attestation certificate rotates: phones with remote provisioning get new
ones that last weeks. Pin nothing but the roots. Google's ML-DSA root signs
only chains of post-quantum keys, so it is not included.

What is reported to root but not enforced: the boot state, whether the
bootloader is locked, the package names and the signing certificate digests.
The host can be set to accept one app only; the phone must then send a chain,
have a verified and locked system, and state exactly that package and signer.

**Not checked: revocation.** Google publishes revoked attestation certificates
online, and the broker does not use the network. The result says so and keeps
the serial numbers, to be looked up elsewhere.

Sources, read on 2026-12-21: the key attestation pages of
[developer.android.com](https://developer.android.com/privacy-and-security/security-key-attestation)
and
[source.android.com](https://source.android.com/docs/security/features/keystore/attestation),
the KeyMint AIDL files in AOSP, and Google's
[verifier](https://github.com/android/keyattestation).

## What the phone must do

1. Know the broker key from enrolment; refuse an unknown `broker` or a bad
   signature without showing an approve button.
2. Refuse an unknown `v`, `kind` or `effect`, any unknown field, and a request
   past `expires`.
3. Draw the card only from the verified bytes. Show the full argv; mark
   anything cut and let the user open it. Show control and bidirectional
   characters escaped. Label `declared` as declared by the agent.
4. For `export`, say that the value cannot be recalled. For a grant over one
   hour, show the end as date and time.
5. Sign with the biometric-bound key only, one prompt per signature.

## What the broker must do

Verify against its stored copy, with an enrolled and unrevoked device, before
`expires`, once. Record it in the audit chain in the same transaction. Nothing
else opens a grant.

An answer to a request is one JSON object of at most 4 KiB with exactly the fields shown
above, in any order. A repeated, unknown, missing or differently cased field is
refused. An invalid answer leaves the request pending, or an agent could kill a
request by answering it badly; the request ends with a valid answer, a denial
or its expiry. Reference code: `internal/grant`.

## Local socket

Between the `sentinel` client and the broker: `/run/sentinel-broker/broker.sock`,
code in `internal/broker`. Anybody can connect; the kernel's peer uid
(`SO_PEERCRED`) decides. Uid 0 is the administrator, the uids given with
`--client` may use the other operations, and the rest get `forbidden` before
anything is read.

One JSON object per line, at most 128 KiB with its newline, answered in order.
Unknown or duplicate fields, another case, invalid UTF-8 or another `v` get
`bad_request`, and an unreadable message also closes the connection. A message
must arrive within 30 seconds. Each uid can hold 32 connections.

```json
{"v":1,"op":"secret_add","body":{"project":"web","name":"token","value":"<base64>","exportable":false,"replace":false}}
{"v":1,"ok":true}
{"v":1,"ok":false,"error":{"code":"exists","message":"..."}}
```

| Operation | Who | Body | Reply body |
|---|---|---|---|
| `ping` | client | none | none |
| `status` | client | none | `version`, `started`, `uid`, `key`, `hardening`; `secrets` (count) for root only |
| `secret_add` | root | above | none |
| `secret_list` | root | none | `secrets`: project, name, exportable, created, updated |
| `secret_remove` | root | `project`, `name` | none |
| `audit_list` | root | `after` (record number) | `records`, in order; empty at the end. `detail` is JSON text, so that its hash can be checked |

| `request` | client | `project`, `secrets`, `argv`, `cwd`; optional `ttl_s`, `uses` (1), `destroy`, `session`, `reason`, `kind` (`run`), `profile`, `script` (content, base64) | `id`, `envelope` (text), `expires` |
| `answer` | client | `answer`: the phone's JSON as text, of an approval or of an enrolment | `state`; `answered` for an enrolment, which root still has to confirm |
| `cancel` | requester | `id`, optional `undelivered: true` | none. The caller stopped waiting |
| `wait` (streaming) | requester | `id` | `state`, `reason`, `grant`, `deadline` |
| `run` (streaming) | requester | `grant`, `project`, `argv`, `cwd`, `script` as in the request; without `grant`, in a window: optional `profile`, `secrets` | `exit`, `signal`, `window` (grant id, in a window) |
| `grants` | client | none | `grants` of the caller; root sees all |
| `close` | client | `grant`, or `all: true` | none |
| `device_add` | root | optional `name` | `id`, `expires`, `uri` (base64 of the QR text, **with the one-time code**) |
| `device_wait` (streaming) | root | `id`; optional `seen` | when the phone answered: `state` `answered`, `kid`, `compare`, `name`, `phone_name`, `attestation`, `expires`. When an answer that knew the code was refused for a reason other than `seen`: `state` `waiting` and `problem` |
| `device_confirm` | root | `id`, `compare` | the device |
| `device_reject` | root | `id` | none |
| `device_list` | root | none | `devices`, `active`, `recommended` |
| `device_revoke` | root | `kid` | `recorded`, `already` |
| `profile_list` | client | none | `broken`, `profiles`: name, project, user, effect, `max_ttl_s`, secrets, dirs, number of commands, `sha256` |
| `profile_test` | client | `profile`, `argv`, `cwd`, optional `secrets` | `effect`, `command` (position), `window` (whether a window runs it) |
| `profile_show` | client | `profile` | `allows`, as in a signed request; `[]` when it has only destructive commands |
| `profile_reload` | root | none | as `profile_list` |

Codes: `bad_request`, `too_large`, `forbidden`, `unknown_op`, `not_found`,
`exists`, `busy`, `internal`, `policy` (no approval could allow it), `denied`,
`expired` (the grant's deadline), `locked` (the grant was ended early),
`unavailable`, `needs_approval` (no open window covers the command, and nothing
started). No operation returns a value. The client checks
that the socket's listener runs as the broker's user before it sends one.

A client that tries a `device_*` operation gets `forbidden`, and
`broker.device.refused` goes to the audit log. `device_revoke` closes the grants
of the device whatever happens to its record. With `recorded: false` the key is
refused, but only until a restart: the broker could not write the revocation and
tries again every 10 seconds.

### Streaming operations

`wait`, `run` and `device_wait` can take long. `run` sends any number of events before its
reply, each with at most 32 KiB of output:

```json
{"v":1,"ok":true,"event":{"stream":"stdout","data":"<base64>"}}
{"v":1,"ok":true,"body":{"exit":0}}
```

The client sends nothing after the request; anything it sends, and a
disconnection, ends the operation and kills the command. The broker closes the
connection after the reply. It reads more output only when the previous piece
was sent, so a client that does not read stops its command instead of filling
memory. Each uid can have 24 streaming operations, which leaves connections free
to close a grant.

### From request to command

1. `request`: the broker makes `argv[0]` absolute, looking a bare name up in
   `/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin`. It refuses a
   program when anybody but root can write the file or any directory or link that
   leads to it. Then it asks the policy, checks that the secrets exist and signs.
2. A courier takes `envelope` to the phone and its answer to `answer`. Any client
   may deliver an answer. A client that gives up sends `cancel`.
3. The requester learns the decision from `wait`, never from the courier.
4. `run` repeats the project, arguments and directory. They must equal the signed
   ones; what runs is taken from the signed request. Program and policy are
   checked again.
5. The broker records `broker.run.start` and only then sends the command to the
   execution service. `broker.run.end` says how it ended. Both have the grant,
   the request, the execution user and the SHA-256 of the arguments, each followed by
   a NUL byte. Neither has the arguments or any output.

A grant is closed when its last use has ended. `close` with `all` also denies the
caller's pending requests; from root, everybody's.

**Policy today:** compiled programs, and scripts whose content comes with the
request (below). Exports, other uses of interpreters and programs that run other
programs are refused. Without a profile, programs that
run code or configuration from the working directory (`git`, `docker`,
`terraform`, `npm` and others) are refused too; a profile may allow them, and the
broker then logs a warning when it loads it. The lists are a guard against
mistakes, not a boundary.

Without a profile a command has the effect `modify`. It is `destroy` when the
caller says so, or when a profile of the project describes it as such. A caller
can raise the effect, never lower it.

### Scripts

Two shapes are accepted: `sh`, `dash`, `bash`, `python3`, `perl`, `ruby` or `node`
followed by a script file and its arguments, or a script with a `#!` line that
names one of them. Options, code on the command line, modules and standard input
are refused.

1. The client reads the script, at most 64 KiB of text, and sends it as `script`.
   The broker never opens the caller's file.
2. The signed `argv` starts with the real path of the interpreter and has the
   caller's path of the script. `scripts` has that path and the SHA-256 of the
   content. The broker keeps the content in memory, with the request and its
   grant only.
3. `run` repeats the content. Another digest, path or argument is `denied`, and
   the grant stays unused.
4. The broker checks the approved bytes against the signed digest and sends them
   to the helper. The helper writes them to a new directory (mode 0500, file
   0400) that is neither HOME nor the working directory, runs that copy, and
   removes it at the end.

So a file that changes after the request changes nothing: the approved bytes
run. Files beside the original are not found by the paths that interpreters
derive from the script. A script can still open files by a full path or from its
working directory, such as `. ./lib.sh`: that text is what the owner approves.

The card gets the text too when it has at most 16 KiB. A longer script can be
approved, but only by its digest. The text is in the request and its envelope,
and nowhere else: neither the audit log nor the service log has it.

A window or a profile never covers a script.

### Approved now, run later

Any approval of one command can be kept and used until its deadline, at most 12
hours after it unless root sets another maximum. It is an ordinary grant: `run`
names it in `grant` and repeats the project, arguments, directory and script. No
window uses it, and `run` without `grant` never looks for it.

- **Once.** The use is recorded before the command starts. If the start fails
  after that, the grant is spent and the command does not run. While the execution
  service is down nothing is spent. So repeating the same `run` is always safe,
  with any number of clients: one of them runs it.
- **The same program.** The broker keeps, in memory, the path, device, inode, size,
  modification time and change time of the program's file (for a script, its
  interpreter) as of the request. When any of them differs at the use, as after an
  upgrade, the grant ends with the reason `program` (`locked`) and nothing runs.
  The card does not show this. Not checked: libraries, modules, configuration,
  other programs that it starts, files named in the arguments and the contents of
  the directory. A secret has the value that it has when the command runs.
- **The end.** The deadline, a suspend, a restart of the broker, `close` and the
  revocation of the phone end it, and stop the command if it is running.
- **Memory.** Requests and scripts stay in the broker's locked memory until the
  grant ends. A uid can have 20 open grants, counting its pending requests. The
  next request is refused with `busy` before it reaches the phone; no approval is
  dropped to make room.

`grants` has `uses_left` and `command`, the command in one line of at most 300
characters, for people. Only the caller and root get it.

### Windows and profiles

A profile is a root-owned description of commands
(`deploy/broker/profiles.example.toml`). A window lets the uid that asked for it
run them without a new approval until its deadline.

1. `request` with `kind: "window"` and `profile`. Nothing else describes it:
   project, secrets, user and maximum TTL come from the profile, and the signed
   request states them, with all that the window can run in `allows`. The effect is the worst of the commands a window can
   run; a profile with only destructive ones cannot have a window.
2. `run` without `grant` looks for an open window of the caller, for that
   project, and for `profile` when given. The command must match that profile
   now: program, words, options, values, operands, directory and secrets. It
   gets only the secrets it names. With several windows, the one that ends last
   is used.
3. Otherwise the answer is `needs_approval`. It is only given when nothing
   started, so the client may then ask for an approval of that one command.
   Destructive commands always end here.

**What the approval binds.** The signed request has the profile's name and, in
`allows`, everything that a window on it can run. The broker keeps the SHA-256 of the profile's parsed content with the request
and writes both digests in the same audit record. A window whose profile has
another digest is closed, with the reason `profile`, never used.

Binary, words and expressions of a profile must be printable ASCII, so that the
card can show them exactly. An expression can name any other character as
`\x{00e9}`.

**Changes of the file.** It is read at the start, where an invalid or unsafe file
stops the broker and a missing one means no profiles, and on `profile_reload`.
An edit alone does nothing. A reload first closes the windows, and denies the
pending requests for them, whose profile changed or is gone, and kills their
commands. If the new file cannot be loaded or recorded, every window closes and
no profile can be used until a reload succeeds; commands with their own approval
still run. An approval of one exact command does not depend on the file, but
policy is checked again before it runs.

**Records.** `broker.run.start` and `broker.run.end` also have `profile`,
`profile_sha256` and `command`, the position of the matching entry in the
profile. `broker.profiles.load` has the digests in force. Refusals by policy are
`broker.refused` with the `op` `submit`, `use` or `window` and the digest of the
arguments, at most 10 a minute for each reason; the rest are counted.

### Secrets in the command

Each secret is one environment variable: its name in upper case, with `-` and
`.` as `_`. `my-token` becomes `MY_TOKEN`. The rule is fixed, so the names in the
signed request also say which variables the command gets, and the phone may show
them. Two secrets with the same variable, a name that starts with a digit, `LD_*`
and variables such as `PATH`, `BASH_ENV` or `NODE_OPTIONS` are refused.

The rest of the environment is `PATH`, `HOME` (new and empty), `LANG` and `USER`.
Nothing is inherited. Standard input is empty.

Values that appear in the output are replaced with `[redacted NAME]`, also when
they are split between two pieces. This is best effort: an encoded, reversed or
partial value is not recognised. An approved command can always disclose what it
was given.

## Execution service

Between the broker and `sentinel exec-helper`, which systemd starts as the
execution user for each connection to `/run/sentinel-exec/USER.sock`
(`deploy/broker`). Code: `internal/runner`. The broker checks that root opened
the socket; the helper checks that its peer is the broker's uid.

Frames: one type byte, a 4-byte big-endian length, the payload.

| Type | From | Payload |
|---|---|---|
| `j` | broker, once | job, at most 1 MiB: `{"v":1,"argv":[],"cwd":"","env":[{"name":"","value":"<base64>"}]}` |
| `o`, `e` | helper | output, at most 32 KiB |
| `x` | helper, last | `{"code":0,"signal":0}` |
| `f` | helper, last | why the command did not start or could not be ended |

The connection is the lifeline. When the broker closes its sending side, the
helper kills the command and every descendant with SIGKILL, waits until none is
left and only then answers. It does the same after a normal exit, so nothing
stays in the background. If the helper dies, systemd kills its cgroup.

The helper refuses a directory whose real path is not the signed one.

### Lent keys

For `ssh` the job also has `ssh: {"host_keys": []}` and no variables, and for an AWS
role `aws: {"region"}` ([[ADR-012-lent-keys-for-ssh-and-aws]]). Two more frames, each at most 32 KiB:

| Type | From | Payload |
|---|---|---|
| `q` | helper | a question: one message of the SSH agent protocol, or JSON |
| `r` | broker | its answer; empty means refused |

The helper asks one question at a time, and the broker answers none after the end
of the grant. `broker.ssh.login` is recorded before each signature, with the
fingerprint of the server's key. `broker.run.start` has the account in `ssh`.

The signed `argv` of such a command is `ssh`, `-p PORT` if it is not 22,
`USER@HOST` and the remote command as one text. The caller may write it in several
words or give root's name of the server; the broker signs the canonical form, and
`run` compares that. `secrets` has the key. The caller may leave it out.

For AWS the questions and answers are JSON. `{}` asks for credentials; the reply has
`credentials`, `error`, or `request`: `{url, headers, body}`, a signed `AssumeRole`
that the helper sends to STS. It then asks with `answer: {status, body}` and gets
`credentials` or `error`. An answer is accepted once for each request, and requests
are at least 5 seconds apart.

- The secret `PARTITION.ACCOUNT.ROLE` stands for the role and never becomes a
  variable. The command gets `AWS_CONFIG_FILE`, with a `credential_process`, and
  `AWS_REGION`. No other secret of it may be an `AWS_` variable.
- `broker.run.start` has the role in `aws`. `broker.aws.request` is recorded before
  signing, `broker.aws.issued` (`access_key_id`, `expires`) before the command gets
  credentials, and `broker.aws.refused` has the error code of STS.
- Credentials that would last more than 16 minutes are refused.

An approval that is kept (`--hold`) lends nothing until its command runs.

`/etc/sentinel-broker/exec.toml` maps projects to execution users. The broker
runs one project at a time as each user and answers `busy` to the others,
because processes of the same user can read each other's environment.

## `sentinel run`

It first tries the caller's open windows, unless `--destroy` is given, and then
asks for an approval. `--profile` restricts it to one profile, also for the
approval. With `--no-ask` it never asks, which is meant for work that nobody
watches.

| Exit | Meaning |
|---|---|
| 0-255 | the command's own code; 128+N when signal N ended it |
| 119 | no open window covers it and `--no-ask` was given; nothing ran |
| 120 | refused by policy |
| 121 | broker, agentd or execution service unavailable, or too busy |
| 122 | locked: the grant was ended early |
| 123 | denied, or not approved within 5 minutes |
| 124 | expired: the grant's deadline passed while the command ran |
| 125 | wrong arguments, unknown secret or internal error |
| 130 | the client was interrupted |

`sentinel run --hold --ttl 8h -- CMD` only asks. It prints the grant, exits with 0
once approved and needs `--ttl`, because the default of 15 minutes would waste the
approval. `sentinel run --grant ID -- CMD` uses it and never asks. CMD is repeated
so that a wrong id cannot run another command than the one in the agent's log and
in front of its permission hooks. Its codes: 121 the execution service is down or
busy, and the approval is still good; 122 it ended, was used or the program
changed; 123 not what was approved, or another client is running it; 124 its
deadline passed. The JSON result of `--hold` has the `outcome` `held`, `grant` and
`deadline`.

A command can use the same numbers. `--json` removes the doubt: it writes JSON
lines with `event` `request`, `output` (`stream`, and `text` or base64 `data`)
and a last `result` whose `outcome` is `exited` only when the command ended by
itself; then `exit` and `signal` are the command's. `window` is there when it ran
in one. The outcome of exit 119 is `needs_approval`.

Each uid can have 5 pending requests and make 10 a minute. The excess gets exit
121 without reaching the phone.

**Cool-down.** After 3 requests of a uid in a row without an answer, the broker
refuses its new requests for 15 minutes with `busy` (exit 121). They do not reach
the phone.

- Without an answer means that the request expired, or that its client gave up
  after the courier had it (`cancel`). Those count because a tool that stops its
  commands after two minutes would otherwise never reach the limit. A request
  whose courier failed (`undelivered`) does not count.
- An approval or a denial sets the count to zero and ends a cool-down. A `cancel`,
  a refused answer and `lock --all` do not.
- It is measured with the boot clock, so changing the time does not help.
- Its start is one `broker.refused` record with the reason `cooldown`; the
  refusals that follow are not recorded.
- Windows and other approvals keep working. Root can end it by restarting the broker, which
  also ends all of them.

It protects the owner from a careless agent, not from a hostile one: denials are
not signed, so a program of the agents' user can send one to reset the count.
Work that nobody watches should use `--no-ask`.

`sentinel open PROFILE` uses the same codes, with 0 for an open window. Its JSON
result has the `outcome` `opened`, `grant`, `profile` and `deadline`, and its
`request` event has `allows`.

It never asks anything on a terminal. `--courier agentd` (default) calls
`agentd approval request`. `--courier print --envelope-to X --answer-from Y`
exchanges the two texts through files or descriptors (`fd:N`).

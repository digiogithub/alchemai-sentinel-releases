---
name: sentinel
description: Use credentials without seeing them, through the AlchemAI Sentinel secrets broker (`sentinel` command). The owner approves each command on their phone with a fingerprint, and the command gets the secret in its environment. Use whenever a task needs a token, password, API key, SSH key or AWS credential, when the user asks to save or store a secret, to run something with one, or to leave work approved for the night. Triggers - "sentinel", "secreto", "guarda este token", "credenciales", "clave de API", "usa el token de", "aprobar en el móvil", "secret", "credentials".
---

# Sentinel: use secrets without seeing them

The broker keeps the secrets. You name one and give a command; the owner sees that
exact command on their phone and approves it with a fingerprint; the broker runs it
as another user (`sentinel-run`) with the secret in its environment. You get only
the output, with the value replaced by `[redacted NAME]`.

## Rules

1. **Never see, ask for or handle a value.** Do not ask the user to paste one in the
   chat. Do not read it from `.env`, kvage or a file to work around Sentinel.
2. **Never print, encode, write or send a secret** from an approved command.
3. **One request at a time, and only when it is needed.** Each one makes a phone
   ring. After 3 without an answer in a row, the broker refuses all for 15 minutes.
4. **A denial (123) is final.** Do not ask again, reword it or try another way. Tell
   the user and go on with something else.
5. Never answer an approval yourself, run `sudo sentinel ...`, or touch
   `/etc/sentinel-broker` or `/var/lib/sentinel-broker`.
6. `--reason` says truthfully what the command is for. Use `--destroy` when it
   deletes or overwrites something.
7. If `sentinel` is missing or fails, say so. Do not fall back to plain credentials.

## Save a secret

Only root can, so **the user does it**, in their own terminal. Give them the command
with the names filled in, and wait:

```bash
sudo sentinel secret add --project PROJECT NAME              # asks for the value, no echo
kvage get KEY | sudo sentinel secret add --project PROJECT --trim-newline NAME   # from kvage
```

- They must not run it through you (`!` in the chat, your shell): the value would
  end up in the conversation.
- `NAME` in lower case with hyphens: `github-token`. `--replace` changes a value.
- You cannot list secrets. The user can, with `sudo sentinel secret list`. A missing
  one gives exit 125, "the project has no secret", and the phone does not ring.
- If the user pasted a secret in the chat, tell them that it is exposed and should
  be rotated. Do not repeat it.

## Use a secret

```bash
cd / && sentinel run --project PROJECT --secret NAME --reason "why" -- COMMAND ARGS
```

- **It blocks until the owner answers, up to 5 minutes.** Run it in the background, or
  with a timeout above 5 minutes. A shorter one cancels the request and counts as
  unanswered. Tell the user that their phone is ringing.
- **The variable is the name in upper case, with `-` and `.` as `_`**: `github-token`
  is `GITHUB_TOKEN`. Repeat `--secret` for more.
- **Always `cd /` and give `--project`.** The command starts in your directory, which
  `sentinel-run` often cannot enter, and the default project is the name of that
  directory.
- It does not see your home, your environment or your files, has no standard input,
  and can write only in `/tmp`, which is deleted at the end. Results come back
  through its output.
- **No shell expands the arguments**: `'$GITHUB_TOKEN'` in one stays as it is. When the
  program does not read its variable by itself, use a script.

### With a script

`sh`, `bash`, `python3`, `perl`, `ruby` or `node` with a script **file**. `bash -c` is refused.
The owner reads the text on the phone, so keep it short and clear, under 16 KiB. It
must not depend on files beside it.

```bash
#!/bin/bash
# The token goes through standard input: other users can read a command's arguments.
set -euo pipefail
printf 'Authorization: Bearer %s\n' "$GITHUB_TOKEN" |
  curl -fsS -H @- https://api.github.com/user/repos?per_page=5
```

```bash
f=/absolute/path/list-repos.sh
cd / && sentinel run --project PROJECT --secret github-token --reason "list repos" -- bash "$f"
```

### Refused without a profile (exit 120)

`git`, `docker`, `terraform`, `npm`, `make` and others that run code from the working
directory; interpreters without a file; programs that anybody but root can change.
Call the service's API from a script, or tell the user that a profile is needed.

## Exit codes

A command can use the same numbers; `--json` removes the doubt (`outcome`).

| Code | Meaning | Do |
|---|---|---|
| 119 | no open window and `--no-ask` | leave it for later and report it |
| 120 | refused by policy | change the command; nobody can approve this one |
| 121 | broker or agentd away, project busy, or too many requests | read the message; wait, do not insist |
| 122 | the owner ended the permission | stop and tell the user |
| 123 | denied, or nobody answered in 5 minutes | stop and tell the user |
| 124 | time ran out while it ran | ask with a longer `--ttl` if the user agrees |
| 125 | wrong arguments or missing secret | fix it, or give the user the command to add it |

## Work for the night

Ask while the user is awake. Permissions last 12 hours at most, and end if the machine
suspends or the broker restarts.

- **One known command, once**: `sentinel run --hold --ttl 8h --project P --secret S -- CMD`
  prints an id; later, the same CMD from the same directory with
  `sentinel run --project P --grant ID -- CMD`.
- **Several commands of a kind**: a profile, which root writes. `sentinel profile list` shows them;
  `sentinel open PROFILE --ttl 8h --reason "..."` asks once. Then use
  `sentinel run --no-ask --profile PROFILE -- CMD`, which never rings the phone.
- `sentinel grants` shows what is open. `sentinel lock ID` closes it: do it when you finish.

## SSH and AWS

If root described them in `access.toml`:

- `sentinel run --project P -- ssh USER@HOST 'COMMAND'`. The key stays in the broker. No
  terminal, `scp` or forwarding.
- `sentinel run --project P --secret aws.ACCOUNT.ROLE -- aws ...`. Credentials of 15 minutes.

## What it does not protect

An approved command can leak what it was given, and hiding values in the output is only a
help. While `sentinel doctor` reports `FOUND`, the user must not store serious
credentials on that host; say so if they ask to.

Full guide: `/usr/share/doc/alchemai-sentinel/README.md`, or the same path under
`/usr/local/share` after an installation with curl.

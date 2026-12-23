# Secrets broker: installation

One broker per host, as its own user. Design:
ADR-009 and
[broker-protocol](broker-protocol.md).

| File | Goes to |
|---|---|
| `sentinel-broker.sysusers.conf` | `/etc/sysusers.d/sentinel-broker.conf` |
| `sentinel-broker.service` | `/etc/systemd/system/sentinel-broker.service` |
| `broker.env` | `/etc/sentinel-broker/broker.env` |
| `exec.toml` | `/etc/sentinel-broker/exec.toml` |
| `profiles.example.toml`, edited; optional | `/etc/sentinel-broker/profiles.toml` |
| `access.example.toml`, edited; optional | `/etc/sentinel-broker/access.toml` |
| `sentinel-run.socket`, `sentinel-run@.service` | `/etc/systemd/system/` |

This separates the store from the agents' user. It does not protect it from
root, nor from members of the `docker` group, who are equivalent to root. Take
agents out of `docker` and `sudo` before storing anything that matters
(SEN-US-0098).

## Install the package

For Debian 13 and Ubuntu 24.04 (amd64), or systems based on them. `make deb` builds
it into `bin/`.

```bash
sudo apt install ./alchemai-sentinel_VERSION_amd64.deb
sudo sed -i 's/^SENTINEL_BROKER_ARGS=$/SENTINEL_BROKER_ARGS=--client USER/' /etc/sentinel-broker/broker.env
sudo systemctl restart sentinel-broker
```

`USER` is the one that runs the agents. Until it is named, only root can connect.

- The binary is `/usr/bin/sentinel` and the units are in `/usr/lib/systemd/system`.
  Where this guide edits or copies a unit in `/etc/systemd/system`, use
  `systemctl edit` for a change, and `/usr/lib/systemd/system` as the source of a
  copy. A whole unit in `/etc` would hide the package's one after an upgrade.
- **An upgrade restarts the broker and ends every open grant.** It keeps the
  configuration, the secrets and the phones.
- `apt remove` and `apt purge` keep `/var/lib/sentinel-broker`, with the secrets and
  the audit log, and the users.

The package has no web console. Go on at the checks below.

## Install with curl

`deploy/install.sh` does the steps of the next section from the `.tgz` of a release;
the command is on https://digiogithub.github.io/alchemai-sentinel-releases/. The units go to
`/etc/systemd/system` and an upgrade overwrites them: change them with
`systemctl edit`. To move to the Debian package, remove those units and
`/usr/local/bin/sentinel` first; `/etc/sentinel-broker` and `/var/lib/sentinel-broker`
serve both.

## Install by hand

As root, from a checkout with `bin/sentinel` built:

```bash
install -m 0755 -o root -g root bin/sentinel /usr/local/bin/sentinel
install -D -m 0644 deploy/broker/sentinel-broker.sysusers.conf /etc/sysusers.d/sentinel-broker.conf
systemd-sysusers /etc/sysusers.d/sentinel-broker.conf
install -d -m 0755 /etc/sentinel-broker
install -m 0644 deploy/broker/broker.env /etc/sentinel-broker/broker.env
# Edit broker.env: one --client per user that runs agents.
install -m 0644 deploy/broker/exec.toml /etc/sentinel-broker/exec.toml
install -m 0644 deploy/broker/sentinel-broker.service deploy/broker/sentinel-run.socket \
    deploy/broker/sentinel-run@.service /etc/systemd/system/
systemctl daemon-reload
systemctl enable --now sentinel-run.socket sentinel-broker
journalctl -u sentinel-broker -n 20
```

The log must show `applied=true` for every hardening measure and one
`listening` line. The first start warns that it created an empty store.

Then, as root:

```bash
sentinel secret add --project demo test-token      # asks twice, no echo
sentinel secret list
sentinel secret rm --project demo test-token
```

As the agents' user, `sentinel secret list` must fail with "only root may do
this", and `ls /var/lib/sentinel-broker` with a permission error.

`secret add` replaces an existing secret only with `--replace`, and a secret is
exportable only with `--exportable`. From a pipe the value is stored byte for
byte; `--trim-newline` drops one final newline. To import from kvage, run
`kvage get` as its owner and pipe it into the root command. kvage is not
changed.

## Seal the key

By default the store identity is in clear in
`/var/lib/sentinel-broker/broker.key` (0600). A copy of the disk then opens the
store. systemd can seal the identity with the TPM instead.

Keep another copy of every secret elsewhere first. A sealed identity cannot be
recovered if the TPM is cleared or replaced, or if the PCRs it is bound to
change; PCR 7 (Secure Boot state) is the default of `systemd-creds`. A firmware
update can change it.

**With the package**, one script does option B below, checks the result and goes back
if anything fails. It ends every open grant:

```bash
sudo bash deploy/broker/seal-key.sh      # or /usr/share/doc/alchemai-sentinel/seal-key.sh
```

It uses `sentinel-broker.service.d/sealed-key.conf`, so upgrades of the package keep
it. `apt purge` leaves that file and the credential. By hand:

```bash
systemd-analyze has-tpm2                      # must show +driver, +subsystem and +libraries
systemctl stop sentinel-broker
install -d -m 0700 /etc/credstore.encrypted

# A. New installation, no secrets stored yet: the key never becomes a file.
sentinel broker keygen | systemd-creds encrypt --with-key=host+tpm2 \
    --name=broker-key - /etc/credstore.encrypted/broker-key
rm -f /var/lib/sentinel-broker/secrets.store /var/lib/sentinel-broker/broker.key

# B. Existing store: seal the identity it already uses.
systemd-creds encrypt --with-key=host+tpm2 --name=broker-key \
    /var/lib/sentinel-broker/broker.key /etc/credstore.encrypted/broker-key
```

`-libraries` means that the TPM libraries are missing. On Debian
13: `apt install libtss2-esys-3.0.2-0t64 libtss2-rc0t64 libtss2-mu-4.0.1-0t64
libtss2-tcti-device0t64`. Older systems call the command `systemd-creds has-tpm2`.

`--with-key=host+tpm2` is explicit on purpose: `auto` silently uses only the
host key when there is no TPM.

Uncomment `LoadCredentialEncrypted=` in the unit, add
`--key-credential broker-key` to `broker.env`, run `systemctl daemon-reload` and
start the service. For B, once it starts and lists the secrets, remove
`broker.key`. On an SSD, deleting a file does not guarantee that its content is
gone; A is the clean way.

The log and the `status` operation report `systemd-credential` and `unverified`. The service
receives the same plain file whether or not the credential was sealed, so it
does not claim it. Check it from outside with `systemctl cat sentinel-broker`.

## Roll back

```bash
systemctl disable --now sentinel-broker sentinel-run.socket
rm /etc/systemd/system/sentinel-run.socket /etc/systemd/system/sentinel-run@.service
rm /etc/systemd/system/sentinel-broker.service /etc/sysusers.d/sentinel-broker.conf
rm -r /etc/sentinel-broker
systemctl daemon-reload
```

This leaves `/var/lib/sentinel-broker`, the sealed credential and the users.
Deleting the state directory destroys the secrets and the audit log; do it only
when both are kept elsewhere. Remove the users last (`userdel`), so that their
uids are not reused while files still belong to them.

To go back to an older binary only, replace `/usr/local/bin/sentinel` and restart.

## Command profiles

A profile says what may run in a window without a new approval. Write it in a
file of your own, check it as an ordinary user, and install it as root:

```bash
sentinel profile check ./profiles.toml
install -m 0644 -o root -g root ./profiles.toml /etc/sentinel-broker/profiles.toml
sentinel profile reload
sentinel profile test aws-read --cwd / -- aws ecs describe-services --cluster prod
```

- `check` finds what would stop the broker, and warns about programs that it
  would refuse or that run code from the working directory. Do not ignore those
  warnings: agents may be able to write that directory.
- Nothing changes until the reload. It closes the windows whose profile changed
  and ends their commands. A file that does not load closes every window, and
  the broker does not start with it. A restart closes everything.
- `check` and `sentinel profile show NAME` print each command in the words that
  the phone shows before it approves a window (docs/broker-protocol.md, section
  `allows`). The list must fit in one card of 64 KiB; split a profile that does
  not. Programs, words and expressions are printable ASCII.
- `user` chooses another execution user, which needs its own socket ("Add an
  execution user"). A user with special rights can replace `sudo` for agents.
- Any process of the agents' user can use an open window. Keep long ones narrow.

A window of several hours closes if the host suspends. `systemd-inhibit` can
prevent that; `sentinel open` prints the command.

A destructive command for the night needs its own approval, given before:
`sentinel run --hold --ttl 8h --destroy ... -- CMD` prints an id, and
`sentinel run --grant ID -- CMD` runs it once. An upgrade of the program in between
ends the approval, so mind automatic upgrades. `sudo sentinel grants` lists what is
still open with its command, and `sudo sentinel lock ID` ends it. A user can have 20
of them, windows included.

After 3 requests in a row that nobody answers, a user cannot make new ones for 15
minutes. What is approved goes on. `systemctl restart sentinel-broker` ends the wait,
and closes the windows and approvals too.

## SSH servers

Commands reach a server with a key that stays in the broker. Needs OpenSSH 8.9 or
newer on this host. As root:

```bash
ssh-keygen -t ed25519 -N '' -C '' -f /dev/shm/k        # a key for this use only
sentinel secret add --project web web1-ssh < /dev/shm/k
cat /dev/shm/k.pub                                     # for the server, see below
shred -u /dev/shm/k; rm /dev/shm/k.pub
sentinel access check ./access.toml
install -m 0644 -o root -g root ./access.toml /etc/sentinel-broker/access.toml
systemctl restart sentinel-broker                      # closes every open grant
```

- **Take the host key from the server's console** or another trusted path.
  `ssh-keyscan` alone shows whatever answers. When a server changes its key,
  commands fail until root changes the file.
- On the server, put `restrict` before the key in `authorized_keys`, and
  `command="..."` if one command is enough. The broker's limits end where the
  server begins.
- Agents run `sentinel run --project web -- ssh deploy@web1.example.com 'COMMAND'`.
  The only option accepted is `-p PORT`. There is no terminal, standard input,
  forwarding, `scp` or `sftp`.
- In a profile, the operands are `USER@HOST` and the whole remote command, which
  the server's **shell** interprets. Never let an expression match `;`, `|`, `&`,
  `$`, quotes, backquotes or spaces that you did not write yourself:

```toml
[profile.web1-logs]
project = "web"
secrets = ["web1-ssh"]
dirs = ["/"]
[[profile.web1-logs.command]]
binary = "/usr/bin/ssh"
operands = ["deploy@web1\\.example\\.com", "journalctl -n [0-9]{1,4} -u [a-z-]+"]
effect = "read"
```

  The phone shows these expressions before it approves a window. A port other than
  22 also needs `options = { "-p" = "2222" }`; without it nothing matches.

**The end of a grant ends the connection, not the remote command.** Without a
terminal the server sends it no signal. One that writes output ends at its next
write; a silent or detached one goes on. Write `timeout 10m COMMAND` when that
matters.

## AWS roles

The store has the key of an AWS user, and commands get credentials of a role for 15
minutes, renewed while the grant is open.

1. In AWS, create a user with an access key and one permission, `sts:AssumeRole` on
   the role. The role's trust policy names that user.
2. Describe the role in `access.toml` (see the example), run `sentinel access check`
   and install the file as above. The check prints the name that the secret must
   have, such as `aws.123456789012.web-read`.
3. `sentinel secret add --project web aws.123456789012.web-read`, with the value
   `ACCESS_KEY_ID:SECRET_ACCESS_KEY`, and restart the broker.
4. `sentinel run --project web --secret aws.123456789012.web-read -- aws s3 ls`

- **Credentials that were issued stay valid until their own expiry**, also after
  `sentinel lock`: up to 15 minutes, and about 20 if hostile code of the execution
  user kept a signed request. To cut them sooner, revoke the role's active sessions
  in the IAM console.
- The phone shows account and role, not the region or `session_policy`.
- Any AWS SDK with `credential_process` works. Programs that only read keys from
  variables do not.
- For windows, install the AWS CLI that AWS distributes, a binary (not tested yet). Debian's package is a
  Python script, and a script always needs its own approval.
- The host needs access to `sts.REGION.amazonaws.com`, without a proxy, and a right
  clock.

## Running commands as sentinel-run

An approved command does not run inside the broker's service, whose sandbox it
would inherit. The broker connects to `/run/sentinel-exec/USER.sock`; systemd
starts `USER@.service` for that connection, already as `USER`; and
`sentinel exec-helper` reads one command from the broker and runs it. No code of
ours runs as root, and the broker keeps zero capabilities.

- Only `sentinel-broker` can open the socket (0600), and the helper checks the
  uid of its peer again.
- Each command has its own cgroup. When the grant ends or the client leaves, the
  broker closes the connection, the helper kills the command and all its
  descendants, and systemd kills whatever is left. `RuntimeMaxSec=` is the limit
  if the broker cannot do it. It must stay above the longest grant.
- The command has the network, a new `/tmp` and an empty `HOME`. It cannot write
  to the system, gain privileges, or see homes. With systemd 255 (Ubuntu 24.04) the
  empty directories that stand for `/home` and `/root` can be written; like `/tmp`,
  they belong to that command and vanish with it.

Until a phone is enrolled, the broker refuses every approval.

## Enrol a phone

As root, on a terminal that agents cannot use:

```bash
sentinel device add --name "Pixel 9"
```

It shows a QR, with the same text below it for pasting, and a command to run in
another terminal as the agents' user, which carries the phone's answer through
agentd:

```bash
sentinel device courier ID
```

Scan the QR with the app. Both screens then show a code of 16 characters. Type
`y` only if they are equal. Anything else, or Ctrl-C, rejects the enrolment.

- **Choose the terminal with care.** The QR holds a one-time code. A terminal
  window, tmux or agentd session of the agents' user can be read, and typed
  into, by the agents, `sudo` or not: one could enrol its own key and
  confirm it. Use a text console (Ctrl-Alt-F3) or a remote login as root. The
  command warns when the terminal belongs to another user.
- Do not run it under `script` or with sudo's `log_output`, which would record
  the QR. It refuses to write to a file or a pipe.
- "Hardware NOT PROVEN" means that no attestation arrived. If the app says that
  it sent one, reject. Revoked attestation certificates are never looked up; the
  screen gives the serial numbers to look up by hand.
- Enrol two phones. With one, losing it means that nothing can be approved
  until root enrols another.

To accept only one app, add its package and the SHA-256 of its signing
certificate to `broker.env`: `--device-app com.example.app=AB:CD:...`. Phones
that cannot prove it are then refused.

### A lost phone

```bash
sentinel device list
sentinel device revoke "Pixel 9"      # or its key id
```

Its grants and their commands end at once, and its key never works again. If the
command says that the revocation **could not be recorded**, do not restart the
broker: free disk space and repeat the command until it succeeds, or the key
comes back with the restart.

### If the phone does not ring

- agentd 0.24.0 or newer, and `"approval"` in `on` under `[push]` of its
  `config.toml`. `agentd daemon upgrade` reads the file again and keeps the sessions.
- **Do Not Disturb hides the notification completely**, also from the shade. Allow
  the app there, or approve the work of the night before.
- The request is in the app's Panel in any case. If it is not, close the app and open
  it again.

- A strong face recognition approves like a fingerprint, after a tap on Android's
  confirmation. To approve with the finger only, turn face recognition off for apps in
  the phone's settings.

## Teach the agents

`deploy/skill/sentinel/SKILL.md` tells an agent how to use secrets and when to stop.
Copy its directory to where the agents look for skills, such as `~/.claude/skills`.

## Execution users

### Add an execution user

Commands of the same user can read each other's environment, and the secrets in
it. The broker therefore runs one project at a time as each user and answers
"busy" to the others. A project that needs to overlap with others gets its own
user, here `sentinel-run-web`:

```bash
u=sentinel-run-web
echo "u $u - \"AlchemAI Sentinel commands of web\" / /usr/sbin/nologin" > /etc/sysusers.d/$u.conf
systemd-sysusers /etc/sysusers.d/$u.conf
for f in sentinel-run.socket sentinel-run@.service; do
  sed "s/sentinel-run/$u/g" /etc/systemd/system/$f > /etc/systemd/system/${f/sentinel-run/$u}
done
systemctl daemon-reload
systemctl enable --now $u.socket
# In /etc/sentinel-broker/exec.toml, under [projects]:  web = "sentinel-run-web"
systemctl restart sentinel-broker      # closes every open grant
```

Never add an execution user to `docker`, `sudo` or the agents' groups.

### Let it read a project directory

A command starts in the directory it was approved for, and by default cannot see
any home. Options:

1. **Bind the directory into the unit, read-only (recommended).** Only that
   directory becomes visible, at the same path, without opening the home above
   it, and only root can change which one. With one execution user per project,
   one project's commands do not see another's files.
2. **Keep the project outside homes**, for example in `/srv/PROJECT`. No drop-in
   is needed, but every execution user sees it if its modes allow that.
3. **Permissions on the home**: set `ProtectHome=read-only` and grant
   search access on each parent. It shows more than the project; avoid it.

```bash
mkdir -p /etc/systemd/system/sentinel-run-web@.service.d
cat > /etc/systemd/system/sentinel-run-web@.service.d/project.conf <<'EOT'
[Service]
BindReadOnlyPaths=/home/agent/web
EOT
systemctl daemon-reload
# The files' own modes still apply. If "others" cannot read them:
setfacl -R -m u:sentinel-run-web:rX /home/agent/web
setfacl -R -d -m u:sentinel-run-web:rX /home/agent/web    # files created later
```

A command that must write there needs `BindPaths=` instead, and `rwX`. The agent
owns these files, so it can change what an approved command reads until the
moment it runs: approve commands whose arguments say everything that matters.

### Why not something else

- **Own launcher as root.** Same shape, but our code would run as root and parse
  what the broker sends.
- **`CAP_SETUID` and `CAP_SETGID` in the broker.** Those allow changing to any
  uid, root included, so a bug in the broker becomes root.

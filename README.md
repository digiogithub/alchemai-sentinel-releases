# AlchemAI Sentinel

Your coding agents use your credentials without ever seeing them. An agent asks to run one
command with a secret, you read that exact command on your phone and approve it with your
fingerprint, and the agent gets only the output.

**Website:** https://digiogithub.github.io/alchemai-sentinel-releases/

This repository has the installers, the skill for agents, the guide and the website. The
source code is not here. Copyright (c) 2026 Digio. All rights reserved: see
[`LICENSE`](LICENSE).

> The independent security review is pending. Until then, use credentials with few
> permissions that you can revoke.

## Install

Linux on x86_64 with systemd 252 or later. You also need
[agentd](https://github.com/digiogithub/agentd) 0.24.0 or later on the same machine and
[agentd-app](https://github.com/digiogithub/agentd-app) 1.33.0 or later, paired with it, on an
Android phone.

**Debian 13, Ubuntu 24.04 and systems based on them**

```bash
cd "$(mktemp -d)"
curl -fsSLO https://github.com/digiogithub/alchemai-sentinel-releases/releases/latest/download/alchemai-sentinel_amd64.deb
sudo apt install ./alchemai-sentinel_amd64.deb
sudo sed -i "s/^SENTINEL_BROKER_ARGS=$/SENTINEL_BROKER_ARGS=--client $USER/" /etc/sentinel-broker/broker.env
sudo systemctl restart sentinel-broker
```

**Other systems**

```bash
curl -fsSL https://github.com/digiogithub/alchemai-sentinel-releases/releases/latest/download/install.sh |
  sudo bash -s -- --client "$USER"
```

`--client` names the user that runs your agents. Run the same command again to upgrade. An
upgrade keeps secrets, phones and configuration, and ends every open grant.

## First use

```bash
sentinel doctor                                        # can your agents become root?
sudo sentinel secret add --project demo test-token     # type any value
sudo sentinel device add --name "My phone"             # shows a QR; follow what it says
cd / && sentinel run --project demo --secret test-token --reason "first test" -- /usr/bin/printenv TEST_TOKEN
```

The phone asks, you approve, and the terminal prints `[redacted test-token]`.

## Teach your agents

[`skill/sentinel/SKILL.md`](skill/sentinel/SKILL.md) tells an agent how to ask, what each exit
code means and when to stop. For Claude Code:

```bash
mkdir -p ~/.claude/skills
curl -fsSL https://github.com/digiogithub/alchemai-sentinel-releases/releases/latest/download/sentinel-skill.tgz |
  tar -xz -C ~/.claude/skills
```

Other agents read their own directory, such as `~/.agents/skills`.

## Documents

- [Guide](docs/guide.md): configuration, profiles, SSH, AWS, sealing the key with the TPM.
- [Protocol](docs/broker-protocol.md): what the phone signs, exit codes and `--json`.
- [Third-party licences](THIRD_PARTY_LICENSES)

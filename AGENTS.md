# AGENTS.md

Public face of AlchemAI Sentinel. **Everything here is public**: no customer names, no
internal hosts, no personal data, no backlog.

- `site/`: website. `site/page.html` is the template, `site/text.py` the English and Spanish
  text, `site/build.py OUT` writes the site. Pages deploys it on a push to `main`.
- `install.sh`, `skill/`, `docs/`, `LICENSE`, `THIRD_PARTY_LICENSES`, `VERSION`: copied by `sync.sh`.
  Do not edit them here; the source is the private repository `alchemai-sentinel`.

Release: in the private checkout, tag and `make release TAG=vX.Y.Z`; here, `./sync.sh SRC vX.Y.Z`,
commit, push, then `gh release create vX.Y.Z SRC/bin/release-vX.Y.Z/*`. Pushes and releases need
the product owner's request.

Website claims must be true of the released version. No invented customers, quotes or
figures. Any change of text goes in both languages. Check it in a browser at phone and
desktop width.

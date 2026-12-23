#!/usr/bin/env python3
"""Writes the website into the directory given as argument. No dependencies."""
import html, json, pathlib, re, shutil, sys
from text import T

REPO = "https://github.com/digiogithub/alchemai-sentinel-releases"
SITE = "https://digiogithub.github.io/alchemai-sentinel-releases/"
LATEST = REPO + "/releases/latest/download"
CMD = {
    "deb": f'cd "$(mktemp -d)"\ncurl -fsSLO {LATEST}/alchemai-sentinel_amd64.deb\nsudo apt install ./alchemai-sentinel_amd64.deb\n'
           'sudo sed -i "s/^SENTINEL_BROKER_ARGS=$/SENTINEL_BROKER_ARGS=--client $USER/" /etc/sentinel-broker/broker.env\nsudo systemctl restart sentinel-broker',
    "curl": f'curl -fsSL {LATEST}/install.sh |\n  sudo bash -s -- --client "$USER"',
    "setup": 'sudo sentinel secret add --project demo test-token\nsudo sentinel device add --name "My phone"',
    "run": 'cd / && sentinel run --project demo --secret test-token \\\n  --reason "first test" -- /usr/bin/printenv TEST_TOKEN',
    "skill": f'mkdir -p ~/.claude/skills\ncurl -fsSL {LATEST}/sentinel-skill.tgz |\n  tar -xz -C ~/.claude/skills',
}
here = pathlib.Path(__file__).resolve().parent
out = pathlib.Path(sys.argv[1])
CSP = "default-src 'none'; style-src 'self'; script-src 'self'; img-src 'self'; font-src 'self'; base-uri 'none'; form-action 'none'"


def shell(t, body, root, path, title, extra=""):
    """The document around a page. path is its address below SITE."""
    es = t["lang"] == "es"
    plain = path[3:] if es else path
    foot = (f'<footer class="wrap"><p>{t["f_copy"]}</p><nav aria-label="Digio"><a href="https://digio.es">Digio</a>'
            f'<a href="{REPO}/blob/main/docs/guide.md">{t["f_guide"]}</a><a href="{REPO}/releases">{t["f_rel"]}</a>'
            f'<a href="{REPO}/blob/main/LICENSE">{t["f_lic"]}</a><a href="{root}{"es/" if es else ""}privacy/">{t["f_priv"]}</a></nav></footer>')
    links = "" if path == "404.html" else f"""<link rel="canonical" href="{SITE}{path}">
<link rel="alternate" hreflang="en" href="{SITE}{plain}">
<link rel="alternate" hreflang="es" href="{SITE}es/{plain}">
"""
    return f"""<!doctype html>
<html lang="{t['lang']}">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta http-equiv="Content-Security-Policy" content="{CSP}">
<title>{title}</title>
<meta name="description" content="{t['desc']}">
<meta name="color-scheme" content="light dark">
<link rel="icon" href="{root}assets/icon.svg" type="image/svg+xml">
<link rel="apple-touch-icon" href="{root}assets/apple-touch-icon.png">
{links}<meta property="og:type" content="website">
<meta property="og:title" content="{title}">
<meta property="og:description" content="{t['desc']}">
<meta property="og:url" content="{SITE}{path}">
<meta property="og:image" content="{SITE}assets/og.png">
<meta name="twitter:card" content="summary_large_image">
<link rel="stylesheet" href="{root}assets/site.css">
<script defer src="{root}assets/site.js"></script>
{extra}</head>
<body>
<a class="skip" href="#top">{t['skip']}</a>
{body}
{foot}
</body>
</html>
"""


def write(path, text):
    p = out / path
    p.parent.mkdir(parents=True, exist_ok=True)
    p.write_text(text, encoding="utf-8")


shutil.rmtree(out, ignore_errors=True)
shutil.copytree(here / "assets", out / "assets")
template = (here / "page.html").read_text(encoding="utf-8")
for i, base in enumerate(("", "es/")):
    t = {k: v[i].replace("{repo}", REPO) for k, v in T.items()}
    root = "../" if i else ""
    v = dict(t, root=root, other_url="../" if i else "es/")
    for k, c in CMD.items():
        v["cmd_" + k] = (f'<div class="cmd"><pre tabindex="0">{html.escape(c)}</pre><button type="button" data-copy '
                         f'data-done="{t["copied"]}" data-fail="{t["copy_fail"]}">{t["copy"]}</button></div>')
    v["tag_words"] = "<br>".join(" ".join(f"<span>{w}</span>" for w in line.split()) for line in t["tag"].split("|"))
    qs = [(t[f"q{n}"], t[f"a{n}"]) for n in range(1, 8)]
    v["faq"] = "".join(f"<details><summary>{q}</summary><p>{a}</p></details>" for q, a in qs)
    body = re.sub(r"\{\{(\w+)\}\}", lambda m: v[m.group(1)], template)
    ld = {"@context": "https://schema.org", "@type": "FAQPage", "mainEntity": [
        {"@type": "Question", "name": q, "acceptedAnswer": {"@type": "Answer", "text": a}} for q, a in qs]}
    ld = json.dumps(ld, ensure_ascii=False).replace("</", "<\\/")
    write(base + "index.html", shell(t, body, root, base, t["title"], f'<script type="application/ld+json">{ld}</script>\n'))
    back = f'<main id="top" class="wrap plain"><p><a href="../">{t["back"]}</a></p><h1>{t["priv_h"]}</h1>{t["priv_body"]}</main>'
    write(base + "privacy/index.html", shell(t, back, "../" + root, base + "privacy/", f'{t["priv_h"]} | AlchemAI Sentinel'))
t = {k: v[0] for k, v in T.items()}
root = "/alchemai-sentinel-releases/"
write("404.html", shell(t, f'<main id="top" class="wrap plain"><h1>This door leads nowhere</h1><p>The page does not exist or has moved. '
      f'<span lang="es">La página no existe o se ha movido.</span></p><p><a class="btn" href="{root}">{t["back"]}</a></p></main>',
      root, "404.html", "Page not found | AlchemAI Sentinel", '<meta name="robots" content="noindex">\n'))
write("sitemap.xml", '<?xml version="1.0" encoding="UTF-8"?>\n<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">'
      + "".join(f"<url><loc>{SITE}{p}</loc></url>" for p in ("", "es/", "privacy/", "es/privacy/")) + "</urlset>\n")

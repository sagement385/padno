"""Syncs built Flutter Web bundle into gh_pages_deploy/ (GitHub Pages) and padno_pwa_deploy.zip."""

import os
import shutil
import subprocess
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "build" / "web"
GH = ROOT / "gh_pages_deploy"
PWA = ROOT / "padno_pwa_deploy"
ZIP_PATH = ROOT / "padno_pwa_deploy.zip"


def sync_all() -> None:
    if not (SRC / "index.html").exists():
        raise RuntimeError("build/web/index.html not found; run flutter build web first.")

    # 1. Refresh gh_pages_deploy preserving .git
    GH.mkdir(parents=True, exist_ok=True)
    for entry in list(GH.iterdir()):
        if entry.name == ".git":
            continue
        if entry.is_dir():
            shutil.rmtree(entry)
        else:
            entry.unlink()

    for entry in SRC.iterdir():
        dst = GH / entry.name
        if entry.is_dir():
            shutil.copytree(entry, dst)
        else:
            shutil.copy2(entry, dst)

    # Patch /padno/ base-href & manifest scope + legal pages
    idx_p = GH / "index.html"
    html = idx_p.read_text(encoding="utf-8")
    html = html.replace('<base href="/">', '<base href="/padno/">')
    idx_p.write_text(html, encoding="utf-8")

    man_p = GH / "manifest.json"
    man = man_p.read_text(encoding="utf-8")
    man = man.replace('"start_url": "."', '"start_url": "/padno/"').replace(
        '"scope": "."', '"scope": "/padno/"'
    )
    man_p.write_text(man, encoding="utf-8")

    (GH / ".nojekyll").write_text("", encoding="utf-8")
    docs_dir = ROOT / "docs"
    for src_doc, dst_doc in [
        ("privacy.html", "privacy.html"),
        ("terms.html", "terms.html"),
        ("index.html", "support.html"),
    ]:
        src_file = docs_dir / src_doc
        if src_file.exists():
            content = (
                src_file.read_text(encoding="utf-8")
                .replace("assets/padno-icon.png", "icons/Icon-192.png")
                .replace('href="index.html"', 'href="support.html"')
            )
            (GH / dst_doc).write_text(content, encoding="utf-8")

    # Commit updated gh_pages_deploy cleanly
    if (GH / ".git").exists():
        subprocess.run(["git", "-C", str(GH), "add", "-A"], check=True)
        st = subprocess.run(
            ["git", "-C", str(GH), "status", "--porcelain"],
            capture_output=True,
            text=True,
            check=True,
        ).stdout.strip()
        if st:
            subprocess.run(
                [
                    "git",
                    "-C",
                    str(GH),
                    "commit",
                    "-m",
                    "Update Padno PWA: lossless raw ink + in-editor PDF lecture import",
                ],
                check=True,
            )

    # 2. Refresh padno_pwa_deploy & POSIX padno_pwa_deploy.zip
    if PWA.exists():
        shutil.rmtree(PWA)
    shutil.copytree(SRC, PWA)
    (PWA / "_headers").write_text(
        "/*\n"
        "  X-Content-Type-Options: nosniff\n"
        "  Referrer-Policy: no-referrer\n\n"
        "/index.html\n"
        "  Cache-Control: no-cache\n\n"
        "/*.js\n"
        "  Cache-Control: no-cache\n\n"
        "/*.wasm\n"
        "  Content-Type: application/wasm\n"
        "  Cache-Control: no-cache\n\n"
        "/*.mjs\n"
        "  Content-Type: application/javascript\n"
        "  Cache-Control: no-cache\n",
        encoding="utf-8",
    )
    (PWA / "_redirects").write_text("/* /index.html 200\n", encoding="utf-8")
    (PWA / ".nojekyll").write_text("", encoding="utf-8")

    with zipfile.ZipFile(ZIP_PATH, "w", zipfile.ZIP_DEFLATED) as zf:
        for r, _, fs in os.walk(PWA):
            for fn in fs:
                fp = os.path.join(r, fn)
                zf.write(fp, os.path.relpath(fp, PWA).replace(os.sep, "/"))

    print(
        f"SYNC_DEPLOY_BUNDLES=OK zipMB={ZIP_PATH.stat().st_size / (1024 * 1024):.2f}"
    )


if __name__ == "__main__":
    sync_all()

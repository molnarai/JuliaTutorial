#!/usr/bin/env python3
"""Replace Mermaid blocks in a DokuWiki page with rendered PNG images.

    dokuwiki-mermaid.py PAGE NAMESPACE MEDIA_DIR  < page.txt  > page.txt

Each <code mermaid> ... </code> block (as written by dokuwiki-converter) is
rendered with mermaid-cli to MEDIA_DIR/PAGE-<hash>.png and replaced by
{{NAMESPACE:PAGE-<hash>.png?WIDTH}}. The file name comes from a hash of the
diagram source, so an unchanged diagram is not rendered again and its image
does not change in git. Images are rendered at twice the size and shown at
half, so they stay sharp on high-resolution screens.

mermaid-cli: `mmdc` on PATH, else `npx -y @mermaid-js/mermaid-cli@11`
(MERMAID_CLI overrides the command).
"""
import hashlib
import os
import re
import shlex
import shutil
import struct
import subprocess
import sys
import tempfile

SCALE = 2


def mermaid_cli():
    if os.environ.get("MERMAID_CLI"):
        return shlex.split(os.environ["MERMAID_CLI"])
    if shutil.which("mmdc"):
        return ["mmdc"]
    return ["npx", "-y", "@mermaid-js/mermaid-cli@11"]


def png_width(path):
    with open(path, "rb") as fh:
        head = fh.read(24)
    return struct.unpack(">I", head[16:20])[0]


def render(source, target):
    with tempfile.TemporaryDirectory() as tmp:
        src = os.path.join(tmp, "diagram.mmd")
        with open(src, "w", encoding="utf-8") as fh:
            fh.write(source)
        cmd = mermaid_cli() + ["-i", src, "-o", target, "-b", "white", "-s", str(SCALE), "-q"]
        subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL)


def main(page, namespace, media_dir):
    text = sys.stdin.read()
    os.makedirs(media_dir, exist_ok=True)

    def replace(m):
        source = m.group(1)
        digest = hashlib.sha1(source.encode("utf-8")).hexdigest()[:10]
        name = "%s-%s.png" % (page, digest)
        target = os.path.join(media_dir, name)
        if not os.path.exists(target):
            render(source, target)
        return "{{%s:%s?%d}}" % (namespace, name, png_width(target) // SCALE)

    text = re.sub(r"^<code mermaid>\n(.*?)^</code>[ \t]*$", replace, text, flags=re.M | re.S)
    sys.stdout.write(text)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])

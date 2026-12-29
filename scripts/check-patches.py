#!/usr/bin/env python3
"""Do Potoo's patches still fit a CEF version? Fetches only the files they touch, builds nothing.

    scripts/check-patches.py 160.1.0     exit status 0: they fit, 1: they do not, 3: no connection

Betas count too, so a change that does not fit shows weeks before the version is needed.
"""
import base64, json, re, shutil, subprocess, sys, tempfile, urllib.error, urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

HERE = Path(__file__).resolve().parent.parent / 'patches'
RAW = 'https://raw.githubusercontent.com/chromiumembedded/cef'
GITILES = 'https://chromium.googlesource.com/chromium'


def get(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers={'User-Agent': 'generic-client'}), timeout=60).read()


def touched(patch):
    return re.findall(r'^\+\+\+ (?:b/)?([^\t\n]+)', patch, re.M)


def store(root, name, data):
    (root / name).parent.mkdir(parents=True, exist_ok=True)
    (root / name).write_bytes(data)


def apply(root, patch, strip):
    """What went wrong, or None."""
    done = subprocess.run(['git', 'apply', f'-p{strip}', '-C1', '-'], input=patch.encode(), cwd=root, capture_output=True)
    return done.stderr.decode().strip() if done.returncode else None


def main(version):
    builds = json.loads(get('https://cef-builds.spotifycdn.com/index.json'))['linux64']['versions']
    build = next((b for b in builds if b['cef_version'].startswith(version + '+')), None)
    if not build:
        print(f'CEF {version} is unknown.')
        return 1
    commit, tag, problems = build['cef_version'].split('+g')[1].split('+')[0], build['chromium_version'], []

    def gitiles(repo, at, path):
        return base64.b64decode(get(f'{GITILES}/{repo}/+/{at}/{path}?format=TEXT'))

    with tempfile.TemporaryDirectory() as folder:
        for name in ('cef', 'src', 'ffmpeg'):
            root = Path(folder) / name
            root.mkdir()
            subprocess.run(['git', 'init', '-q', root], check=True)
        cef, src, ffmpeg = (Path(folder) / name for name in ('cef', 'src', 'ffmpeg'))

        def fetch(root, names, source):
            for name in names:
                try:
                    store(root, name, source(name))
                except urllib.error.HTTPError as error:
                    if error.code != 404:
                        raise
                    problems.append(f'{name} is gone')

        ours = (HERE / 'cef.patch').read_text()
        fetch(cef, touched(ours), lambda name: get(f'{RAW}/{commit}/{name}'))
        problems.append(apply(cef, ours, 1))

        # Chromium: CEF's own patches come first, as far as they touch the same files
        ours = (HERE / 'chromium.patch').read_text()
        files = touched(ours)
        fetch(src, files, lambda name: gitiles('src', tag, name))
        config = get(f'{RAW}/{commit}/patch/patch.cfg').decode()
        names = re.findall(r"^\s*'name': '([^']+)'", config, re.M)
        with ThreadPoolExecutor(8) as pool:
            patches = list(pool.map(lambda name: get(f'{RAW}/{commit}/patch/patches/{name}.patch').decode(errors='replace'), names))
        for name, patch in zip(names, patches):
            if not set(files) & set(touched(patch)):
                continue
            for part in re.split(r'^(?=diff --git )', patch, flags=re.M):
                if set(files) & set(touched(part)) and (error := apply(src, part, 0)):
                    problems.append(f"CEF's {name}: {error}")
        problems.append(apply(src, ours, 1))

        # The one before CEF's own patches, which do not touch that file
        ours = (HERE / 'media.patch').read_text()
        fetch(src, touched(ours), lambda name: gitiles('src', tag, name))
        problems.append(apply(src, ours, 1))

        # FFmpeg: the revision is in Chromium's DEPS
        ours = (HERE / 'ffmpeg.patch').read_text()
        revision = re.search(r"'ffmpeg_revision': '([0-9a-f]{40})'", gitiles('src', tag, 'DEPS').decode()).group(1)
        fetch(ffmpeg, touched(ours), lambda name: gitiles('third_party/ffmpeg', revision, name))
        problems.append(apply(ffmpeg, ours, 1))

    problems = [p for p in problems if p]
    print(f'CEF {version} (Chromium {tag}): ' + ('the patches fit.' if not problems else 'the patches do not fit:'))
    for problem in problems:
        print('  ' + problem.replace('\n', '\n  '))
    return 1 if problems else 0


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    try:
        sys.exit(main(sys.argv[1]))
    except OSError as error:
        print(f'No connection: {error}')
        sys.exit(3)

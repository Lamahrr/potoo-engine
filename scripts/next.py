#!/usr/bin/env python3
"""Which CEF to build.

    scripts/next.py 158.0.7 [160.0.4 ...]   the versions already built; prints the next one, or nothing
    scripts/next.py --source 158.0.7        "<commit> <branch>" of a version
    scripts/next.py --beta 158.0.7          the newest beta of the branch that comes after, or nothing

Follows Chrome's extended stable branch (156, 160, 164, ...): CEF only has every other Chromium, and those get fixes
for eight weeks. Never goes back to an older Chromium, that would break people's profiles.
"""
import json, os, re, sys, time, urllib.request


def get(url):
    headers = {'User-Agent': 'generic-client'}
    # Without it, GitHub's machines share one small limit
    if url.startswith('https://api.github.com/') and os.environ.get('GH_TOKEN'):
        headers['Authorization'] = 'Bearer ' + os.environ['GH_TOKEN']
    for wait in (5, 20, 60, None):
        try:
            return json.load(urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=30))
        except OSError:
            if wait is None:
                raise
            time.sleep(wait)


def key(version):
    return [int(part) for part in version.split('.')]


def major(version):
    return key(version)[0]


def choose(built, stable, extended):
    ours = max(built, key=key)
    fitting = [v for v in stable if key(v) > key(ours) and (major(v) == major(ours) or major(v) in extended)]
    return max(fitting, key=key, default=None)


def beta(built, versions, stable):
    coming = major(max(built, key=key)) // 4 * 4 + 4
    return max((v for v in versions if major(v) == coming and v not in stable), key=key, default=None)


def main(args):
    # Like 158.0.7+g8900448+chromium-158.0.8127.108; very old ones look different
    builds = [b for b in get('https://cef-builds.spotifycdn.com/index.json')['linux64']['versions']
              if re.match(r'\d+\.\d+\.\d+\+g', b['cef_version'])]
    full = {b['cef_version'].split('+')[0]: b['cef_version'] for b in builds}
    stable = {b['cef_version'].split('+')[0] for b in builds if b['channel'] == 'stable'}
    if args[0] == '--source':
        _, commit, chromium = full[args[1]].split('+')
        sha = get(f'https://api.github.com/repos/chromiumembedded/cef/commits/{commit[1:]}')['sha']
        print(sha, chromium.split('.')[2])
    elif args[0] == '--beta':
        print(beta(args[1:], full, stable) or '')
    else:
        # Only listed for Windows and Mac, but it is the same source code
        releases = get('https://versionhistory.googleapis.com/v1/chrome/platforms/win/channels/extended/versions/all/releases'
                       '?pageSize=60&order_by=starttime%20desc')['releases']
        print(choose(args, stable, {major(r['version']) for r in releases}) or '')


if __name__ == '__main__':
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    main(sys.argv[1:])

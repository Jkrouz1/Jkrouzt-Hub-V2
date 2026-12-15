#!/usr/bin/env python3
"""Generate the immutable-tag release manifest for the Jkrouzt Hub V2 runtime."""
import argparse, hashlib, json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
parser = argparse.ArgumentParser()
parser.add_argument('--tag', default='hub-v2.24.5')
parser.add_argument('--channel', default='stable')
parser.add_argument('--output', default='release-manifest.json')
args = parser.parse_args()
base = f'https://raw.githubusercontent.com/Jkrouz1/Jkrouzt-Hub-V2/refs/tags/{args.tag}'
paths = [ROOT / 'Jkrouzt.bundle.luau']
for folder in ('Assets', 'BootstrapperAssets'):
    paths.extend(p for p in (ROOT / folder).rglob('*') if p.is_file())
files = []
for path in sorted(set(paths), key=lambda p: p.relative_to(ROOT).as_posix()):
    rel = path.relative_to(ROOT).as_posix()
    body = path.read_bytes()
    files.append({
        'path': rel,
        'url': f'{base}/{rel}',
        'bytes': len(body),
        'sha256': hashlib.sha256(body).hexdigest(),
        'required': True,
    })
manifest = {
    'schema': 1,
    'product': 'Jkrouzt Hub V2',
    'version': '2.24.5',
    'bootstrapperVersion': '5.6.0',
    'channel': args.channel,
    'tag': args.tag,
    'entrypoint': 'Jkrouzt.bundle.luau',
    'files': files,
}
out = ROOT / args.output
out.write_text(json.dumps(manifest, indent=2) + '\n', encoding='utf-8')
print(f'generated {out.name}: {len(files)} files, {sum(x["bytes"] for x in files):,} bytes')

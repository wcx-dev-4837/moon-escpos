"""Conservative source inventory, manifest integrity, and engineering history audit."""
from __future__ import annotations

from pathlib import Path
import json
import subprocess
import tomllib

ROOT = Path(__file__).resolve().parents[1]
EXPECTED_TARGETS = ['wasm', 'wasm-gc', 'js', 'native']


def git(*args: str) -> str:
    return subprocess.check_output(['git', *args], cwd=ROOT).decode('utf-8').strip()


def read_manifest(path: Path | str, readme_path: Path | str | None = None) -> dict:
    """Validate moon.mod release identity without hardcoding one package version."""
    manifest = tomllib.loads(Path(path).read_text(encoding='utf-8'))
    for field in ('name', 'version', 'readme', 'repository', 'license', 'description'):
        val = manifest.get(field)
        if not isinstance(val, str) or not val.strip():
            raise ValueError(f'Manifest requires a nonempty string {field}')
    if manifest['repository'] != f"https://github.com/{manifest['name']}":
        raise ValueError('Manifest repository must match the module identity')
    if manifest['license'] != 'MIT':
        raise ValueError('Manifest license must be MIT')
    targets = manifest.get('supported_targets')
    if targets != EXPECTED_TARGETS:
        raise ValueError(f'Manifest supported_targets must equal {EXPECTED_TARGETS}')
    if 'deps' in manifest:
        raise ValueError('Core module must remain zero-dependency (moonbitlang/core only)')
    if readme_path is not None:
        readme_text = Path(readme_path).read_text(encoding='utf-8')
        expected_install = f"moon add {manifest['name']}@{manifest['version']}"
        if not any(line.strip() == expected_install for line in readme_text.splitlines()):
            raise ValueError(f'README install snippet missing {expected_install!r}')
    return manifest


def count_substantive_lines(path: Path) -> tuple[int, int]:
    lines = path.read_text(encoding='utf-8').splitlines()
    substantive = sum(
        bool(line.strip()) and not line.strip().startswith(('//', 'pub extend'))
        for line in lines
    )
    return len(lines), substantive


def collect_production_inventory(root: Path) -> list[dict]:
    candidates = list(root.glob('*.mbt')) + list((root / 'retail').glob('*.mbt'))
    inventory = []
    for p in sorted(candidates, key=lambda item: item.relative_to(root).as_posix()):
        if p.name.endswith(('_test.mbt', '_wbtest.mbt')):
            continue
        physical, substantive = count_substantive_lines(p)
        inventory.append({
            'file': p.relative_to(root).as_posix(),
            'physical': physical,
            'nonblank_noncomment': substantive,
        })
    return inventory


def main() -> None:
    manifest = read_manifest(ROOT / 'moon.mod', ROOT / 'README.md')
    inventory = collect_production_inventory(ROOT)
    total_substantive = sum(row['nonblank_noncomment'] for row in inventory)
    total_physical = sum(row['physical'] for row in inventory)
    assert total_substantive >= 2500, total_substantive

    # Conservative commit audit: exclude merge commits and doc/format-only commits.
    meaningful = []
    for sha in git('rev-list', '--reverse', '--no-merges', 'HEAD').splitlines():
        files = git('diff-tree', '--root', '--no-commit-id', '--name-only', '-r', sha).splitlines()
        implementation = [
            f for f in files
            if f.endswith('.mbt')
            and not f.endswith(('_test.mbt', '_wbtest.mbt'))
            and not f.startswith(('cmd/', 'examples/'))
        ]
        tests = [
            f for f in files
            if f.endswith(('_test.mbt', '_wbtest.mbt', '.test.mjs', '.test.cjs'))
        ]
        independent_validation = any(
            f in files
            for f in (
                'scripts/differential.py',
                'scripts/cli_smoke.py',
                '.github/scripts/check-package.ps1',
            )
        )
        downstream = any(f.startswith('examples/') and f.endswith('.mbt') for f in files)
        if implementation or tests or independent_validation or downstream:
            meaningful.append({
                'sha': sha,
                'purpose': git('show', '-s', '--format=%s', sha),
                'files': files,
            })
    assert len(meaningful) >= 20, len(meaningful)

    print(json.dumps({
        'module': manifest['name'],
        'version': manifest['version'],
        'production_inventory': inventory,
        'substantive_lines': total_substantive,
        'physical_production_lines': total_physical,
        'conservative_engineering_commits': len(meaningful),
    }, indent=2))


if __name__ == '__main__':
    main()

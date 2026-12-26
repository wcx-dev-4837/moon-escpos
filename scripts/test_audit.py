"""Release manifest and version-sync regression tests; no Git or network required."""
from pathlib import Path
import tempfile
import unittest

from audit import EXPECTED_TARGETS, read_manifest


def make_manifest_text(
    name: str = 'wcx-dev-4837/moon-escpos',
    version: str = '0.3.1',
    repository: str | None = None,
    license_name: str = 'MIT',
    targets: list[str] | None = None,
    extra: str = '',
) -> str:
    repo = repository if repository is not None else f'https://github.com/{name}'
    tgt = targets if targets is not None else EXPECTED_TARGETS
    lines = [
        f'name = "{name}"',
        f'version = "{version}"',
        'readme = "README.md"',
        f'repository = "{repo}"',
        f'license = "{license_name}"',
        'description = "Pure MoonBit ESC/POS receipt engine"',
        f'supported_targets = {tgt!r}',
    ]
    if extra:
        lines.append(extra)
    return '\n'.join(lines) + '\n'


class ManifestAuditTests(unittest.TestCase):
    def check_manifest(self, mod_text: str, readme_text: str | None = None) -> dict:
        with tempfile.TemporaryDirectory() as tmp:
            mod_path = Path(tmp) / 'moon.mod'
            mod_path.write_text(mod_text, encoding='utf-8')
            readme_path = None
            if readme_text is not None:
                readme_path = Path(tmp) / 'README.md'
                readme_path.write_text(readme_text, encoding='utf-8')
            return read_manifest(mod_path, readme_path)

    def test_release_versions_and_readme_sync_are_accepted(self) -> None:
        for name, version in [
            ('wcx-dev-4837/moon-escpos', '0.3.1'),
            ('wcx-dev-4837/moon-escpos', '0.3.2'),
            ('example/escpos-next', '1.0.0-rc.1'),
        ]:
            with self.subTest(name=name, version=version):
                readme = f'Run:\n```sh\nmoon add {name}@{version}\n```\n'
                manifest = self.check_manifest(make_manifest_text(name=name, version=version), readme)
                self.assertEqual(manifest['name'], name)
                self.assertEqual(manifest['version'], version)

    def test_missing_or_blank_required_fields_are_rejected(self) -> None:
        for field in ('name', 'version', 'readme', 'repository', 'license', 'description'):
            for bad in ('""', '"   "', '42'):
                with self.subTest(field=field, bad=bad):
                    text = make_manifest_text()
                    replaced = '\n'.join(
                        f'{field} = {bad}' if line.startswith(f'{field} =') else line
                        for line in text.splitlines()
                    ) + '\n'
                    with self.assertRaises(ValueError):
                        self.check_manifest(replaced)

    def test_repository_mismatch_is_rejected(self) -> None:
        with self.assertRaises(ValueError):
            self.check_manifest(make_manifest_text(repository='https://github.com/other/wrong'))

    def test_non_four_backend_target_list_is_rejected(self) -> None:
        with self.assertRaises(ValueError):
            self.check_manifest(make_manifest_text(targets=['js', 'wasm-gc']))

    def test_external_runtime_dependencies_are_rejected(self) -> None:
        with self.assertRaises(ValueError):
            self.check_manifest(make_manifest_text(extra='[deps]\nfoo = "0.1.0"'))

    def test_readme_must_contain_the_complete_install_command(self) -> None:
        mod_text = make_manifest_text(version='0.4.0')
        install = 'moon add wcx-dev-4837/moon-escpos@0.4.0'
        for command in [f'{install}-rc.1', f'{install}+build.2', f'# {install}', f'echo {install}']:
            with self.subTest(command=command):
                with self.assertRaises(ValueError):
                    self.check_manifest(mod_text, f'moon update\n{command}\n')
        self.check_manifest(mod_text, f'moon update\n  {install}  \n')

    def test_readme_install_version_drift_is_rejected(self) -> None:
        mod_text = make_manifest_text(version='0.3.2')
        stale_readme = 'moon add wcx-dev-4837/moon-escpos@0.3.1\n'
        with self.assertRaises(ValueError):
            self.check_manifest(mod_text, stale_readme)


if __name__ == '__main__':
    unittest.main()

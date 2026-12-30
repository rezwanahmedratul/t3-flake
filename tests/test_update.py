"""Offline unit tests for scripts/update.sh: python3 -m unittest discover -s tests."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[1]
FAKE_DIGEST = "sha256:" + "ab" * 32
FAKE_SRI = "sha256-q6urq6urq6urq6urq6urq6urq6urq6urq6urq6urq6s="


def release(version, *, missing_asset=None, bad_digest_asset=None, versioned_appimage=False):
    is_nightly = "-" in version
    if versioned_appimage:
        linux_x64_app = f"T3-Code-{version}-x86_64.AppImage"
        linux_arm_app = f"T3-Code-{version}-arm64.AppImage"
    elif is_nightly:
        linux_x64_app = "T3-Code-Nightly-x86_64.AppImage"
        linux_arm_app = "T3-Code-Nightly-arm64.AppImage"
    else:
        linux_x64_app = "T3-Code-x86_64.AppImage"
        linux_arm_app = "T3-Code-arm64.AppImage"

    names = [
        linux_x64_app,
        linux_arm_app,
        f"T3-Code-{version}-arm64.zip",
        f"t3-{version}-linux-x64.tar.gz",
        f"t3-{version}-linux-arm64.tar.gz",
        f"t3-{version}-darwin-arm64.tar.gz",
    ]
    assets = []
    for name in names:
        if name == missing_asset:
            continue
        digest = None if name == bad_digest_asset else FAKE_DIGEST
        assets.append({
            "name": name,
            "digest": digest,
            "browser_download_url": f"https://example.com/releases/download/v{version}/{name}",
        })

    return {
        "tag_name": f"v{version}",
        "prerelease": is_nightly,
        "body": f"Release notes for {version}",
        "html_url": f"https://example.com/{version}",
        "assets": assets,
    }


class UpdateTest(unittest.TestCase):
    def run_update(self, releases, *, fail_api=False, env_extra=None):
        with tempfile.TemporaryDirectory() as directory:
            work = Path(directory)
            (work / "releases.json").write_text(json.dumps(releases))
            curl = work / "curl"
            curl.write_text('''#!/usr/bin/env python3
import os, pathlib, sys
root = pathlib.Path(os.environ["FIXTURES"])
if os.environ.get("FAIL_API") == "1":
    sys.exit(22)
if sys.argv[-1] != "https://api.github.com/repos/pingdotgg/t3code/releases?per_page=100":
    sys.exit(22)
print((root / "releases.json").read_text())
''')
            curl.chmod(0o755)
            env = {
                **os.environ,
                "PATH": str(work) + os.pathsep + os.environ["PATH"],
                "FIXTURES": str(work),
                "RELEASE_NOTES_DIR": str(work / "notes"),
                "FAIL_API": "1" if fail_api else "0",
            }
            if env_extra:
                env.update(env_extra)
            result = subprocess.run(
                ["bash", str(ROOT / "scripts" / "update.sh")],
                env=env,
                text=True,
                capture_output=True,
            )
            notes_dir = work / "notes"
            notes = {p.name: p.read_text() for p in notes_dir.glob("*")} if notes_dir.exists() else {}
            return result, notes

    def test_selects_stable_and_nightly_with_all_platforms_and_cli(self):
        result, notes = self.run_update([
            release("1.0.1-preview.20260923.4"),
            release("1.0.1-nightly.20260923.2"),
            release("1.0.0"),
            release("1.0.1-nightly.20260923.1"),
            release("0.9.0"),
        ])
        self.assertEqual(result.returncode, 0, result.stderr)
        data = json.loads(result.stdout)
        self.assertEqual(data["stable"]["version"], "1.0.0")
        self.assertEqual(data["nightly"]["version"], "1.0.1-nightly.20260923.2")
        for ch in ("stable", "nightly"):
            for kind in ("desktop", "cli"):
                self.assertEqual(
                    set(data[ch][kind].keys()),
                    {"x86_64-linux", "aarch64-linux", "aarch64-darwin"},
                )
                for entry in data[ch][kind].values():
                    self.assertEqual(entry["hash"], FAKE_SRI)
                    self.assertTrue(entry["url"].startswith("https://example.com/releases/download/v"))
        self.assertEqual(notes, {
            "stable.md": "Release notes for 1.0.0\n",
            "stable.url": "https://example.com/1.0.0\n",
            "nightly.md": "Release notes for 1.0.1-nightly.20260923.2\n",
            "nightly.url": "https://example.com/1.0.1-nightly.20260923.2\n",
        })

    def test_skips_incomplete_desktop_or_cli_releases(self):
        cases = [
            ("1.0.1", "T3-Code-arm64.AppImage", "missing"),
            ("1.0.1", "t3-1.0.1-linux-x64.tar.gz", "missing"),
            ("1.0.1", "T3-Code-x86_64.AppImage", "digest"),
            ("1.0.1-nightly.20260923.2", "t3-1.0.1-nightly.20260923.2-darwin-arm64.tar.gz", "missing"),
            ("1.0.1-nightly.20260923.2", "T3-Code-Nightly-arm64.AppImage", "digest"),
        ]
        for version, asset, mode in cases:
            with self.subTest(version=version, asset=asset, mode=mode):
                cand = release(
                    version,
                    missing_asset=asset if mode == "missing" else None,
                    bad_digest_asset=asset if mode == "digest" else None,
                )
                result, _ = self.run_update([
                    cand,
                    release("1.0.0"),
                    release("1.0.1-nightly.20260923.1"),
                ])
                self.assertEqual(result.returncode, 0, result.stderr)
                data = json.loads(result.stdout)
                self.assertEqual(data["stable"]["version"], "1.0.0")
                self.assertEqual(data["nightly"]["version"], "1.0.1-nightly.20260923.1")
                self.assertIn("is not ready", result.stderr)

    def test_channel_names_do_not_cross(self):
        nightly = release("1.0.1-nightly.20260923.2")
        nightly["assets"][0]["name"] = "T3-Code-x86_64.AppImage"
        result, _ = self.run_update([
            nightly,
            release("1.0.1-nightly.20260923.1"),
            release("1.0.0"),
        ])
        self.assertEqual(result.returncode, 0, result.stderr)
        data = json.loads(result.stdout)
        self.assertEqual(data["nightly"]["version"], "1.0.1-nightly.20260923.1")
        self.assertIn("is not ready", result.stderr)

    def test_single_channel_preserves_other_channel(self):
        with tempfile.TemporaryDirectory() as directory:
            existing = Path(directory) / "sources.json"
            existing.write_text(json.dumps({
                "stable": {"version": "0.9.9", "desktop": {}, "cli": {}},
                "nightly": {"version": "0.9.9-nightly.20260101.1", "desktop": {}, "cli": {}},
            }))
            result, notes = self.run_update(
                [release("1.0.0"), release("1.0.1-nightly.20260923.2")],
                env_extra={"CHANNEL": "stable", "SOURCES_FILE": str(existing)},
            )
            self.assertEqual(result.returncode, 0, result.stderr)
            data = json.loads(result.stdout)
            self.assertEqual(data["stable"]["version"], "1.0.0")
            self.assertEqual(data["nightly"]["version"], "0.9.9-nightly.20260101.1")
            self.assertEqual(set(notes.keys()), {"stable.md", "stable.url"})

    def test_accepts_legacy_versioned_appimage_names(self):
        result, _ = self.run_update([
            release("1.0.0", versioned_appimage=True),
            release("1.0.1-nightly.20260923.2", versioned_appimage=True),
        ])
        self.assertEqual(result.returncode, 0, result.stderr)
        data = json.loads(result.stdout)
        self.assertEqual(data["stable"]["desktop"]["x86_64-linux"]["file"], "T3-Code-1.0.0-x86_64.AppImage")
        self.assertEqual(data["nightly"]["desktop"]["aarch64-linux"]["file"], "T3-Code-1.0.1-nightly.20260923.2-arm64.AppImage")

    def test_sanitizes_mentions_in_release_notes(self):
        stable = release("1.0.0")
        stable["body"] = (
            "* fix: thing by @alice and (@bob) from @org/team\n"
            "@leading-user email user@example.com "
            "url https://example.com/@author/post code `@keep`"
        )
        nightly = release("1.0.1-nightly.20260923.2")
        result, notes = self.run_update([stable, nightly])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(
            notes["stable.md"],
            "* fix: thing by alice and (bob) from org/team\n"
            "leading-user email user@example.com "
            "url https://example.com/@author/post code `@keep`\n",
        )

    def test_missing_channel_or_api_failure_aborts_cleanly(self):
        for releases, fail_api in [([release("1.0.0")], False), ([], True)]:
            result, notes = self.run_update(releases, fail_api=fail_api)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(result.stdout, "")
            self.assertEqual(notes, {})


if __name__ == "__main__":
    unittest.main()

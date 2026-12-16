#!/usr/bin/env python3
"""Patches build hooks in the build-local pub cache so the F-Droid build uses
PDFium and SQLCipher compiled from source.

Usage: patch_hooks.py <pub-cache> <pubspec.lock> <pdfium-archive-dir> <pdfium-branch>

Each patch checks that its exact target text exists and stops the build when
it does not, so a package upgrade cannot silently skip a patch.
"""

import re
import sys
from pathlib import Path


def locked_version(lock_text: str, package: str) -> str:
    match = re.search(
        rf"^  {re.escape(package)}:\n(?:    .*\n)*?    version: \"([^\"]+)\"",
        lock_text,
        re.MULTILINE,
    )
    if not match:
        sys.exit(f"patch_hooks: {package} is not in pubspec.lock")
    return match.group(1)


def replace_once(path: Path, old: str, new: str) -> None:
    text = path.read_text()
    if text.count(old) != 1:
        sys.exit(f"patch_hooks: expected exactly one target in {path}; update tool/fdroid/patch_hooks.py")
    path.write_text(text.replace(old, new))


def main() -> None:
    pub_cache, lock_path, pdfium_dir, pdfium_branch = sys.argv[1:5]
    hosted = Path(pub_cache) / "hosted" / "pub.dev"
    lock = Path(lock_path).read_text()

    sqlite3 = hosted / f"sqlite3-{locked_version(lock, 'sqlite3')}"
    replace_once(
        sqlite3 / "lib/src/hook/compile/description.dart",
        "if (digest.toString() != hash) {",
        "if (digest.toString() != hash && this is! PrecompiledForTesting) {",
    )

    pdfium_dart = hosted / f"pdfium_dart-{locked_version(lock, 'pdfium_dart')}"
    release = pdfium_branch.replace("/", "%2F")
    integrity = (pdfium_dart / "lib/src/pdfium_archive_integrity.dart").read_text()
    if f"const pdfiumRelease = '{release}';" not in integrity:
        sys.exit(f"patch_hooks: pdfium_dart no longer pins {pdfium_branch}; update PDFIUM_BRANCH in tool/fdroid/pins.env")
    replace_once(
        pdfium_dart / "hook/build.dart",
        """  final response = await getPdfiumArchiveWithApiFallback(archiveUri);
  if (response.statusCode != 200) {
    throw Exception(
      'Failed to download PDFium: HTTP ${response.statusCode} $archiveUri',
    );
  }

  verifyPdfiumArchive(archiveName, response.bodyBytes);
  final archive = TarDecoder().decodeBytes(
    GZipDecoder().decodeBytes(response.bodyBytes),
  );""",
        f"""  final bodyBytes = await File('{pdfium_dir}/$archiveName').readAsBytes();
  final archive = TarDecoder().decodeBytes(
    GZipDecoder().decodeBytes(bodyBytes),
  );""",
    )

    jni = hosted / f"jni-{locked_version(lock, 'jni')}"
    replace_once(
        jni / "src/CMakeLists.txt",
        "project(jni_library VERSION 0.0.1 LANGUAGES C)\n",
        'project(jni_library VERSION 0.0.1 LANGUAGES C)\nadd_link_options("LINKER:--build-id=none")\n',
    )


if __name__ == "__main__":
    main()

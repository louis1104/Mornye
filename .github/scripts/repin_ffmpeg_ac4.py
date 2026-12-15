#!/usr/bin/env python3
"""Re-pins the AC-4 FFmpeg source of scripts/build_android_dolby.sh when it is gone.

The Android build downloads FFmpeg 6.0.1 with an AC-4 decoder from a
third-party repository, pinned to one commit. When that repository's history
is rewritten the pinned commit disappears, codeload answers 404 and the whole
Android build fails at the :app:buildDolbyDecoder task.

This step runs on the build machine only and never changes the tracked file in
git, so merging upstream never conflicts with it:

* if the commit the script pins can still be downloaded, nothing is changed
  (this includes the day upstream pins a new commit that works);
* if it answers 404, the script is pointed at FALLBACK_REVISION, a full commit
  of the same repository's ffmpeg-6.0.1 branch, together with the SHA-256 of
  the tarball downloaded now. The commit id fixes the content, so the checksum
  only has to agree with the file used for the build. The source link in
  assets/licenses/ffmpeg.txt is updated too, so the app's notice stays true.

    python3 .github/scripts/repin_ffmpeg_ac4.py scripts/build_android_dolby.sh
"""

import hashlib
import io
import os
import re
import sys
import tarfile
import urllib.error
import urllib.request

BASE = os.environ.get(
    "AC4_CODELOAD_BASE", "https://codeload.github.com/ferrellsl/ffmpeg-ac4/tar.gz"
)
# Tip of the ffmpeg-6.0.1 branch (FFmpeg 6.0.1 plus the AC-4 decoder) when the
# original pin was found to be gone.
FALLBACK_REVISION = "0019ba9f7ff80afffda0d5a043bd2af580b779a7"

REVISION = re.compile(r"^revision=([0-9a-f]{40})$", re.MULTILINE)
CHECKSUM = re.compile(
    r'(fetch "https://codeload\.github\.com/ferrellsl/ffmpeg-ac4/tar\.gz/\$revision"'
    r' "\$work/ffmpeg\.tar\.gz" \\\n\s+)([0-9a-f]{64})'
)
# What the build needs from the source tree.
REQUIRED = ("/configure", "/libavcodec/ac4dec.c", "/libavcodec/allcodecs.c")


def download(revision):
    """The tarball bytes, or None when the commit does not exist."""
    try:
        with urllib.request.urlopen(f"{BASE}/{revision}", timeout=300) as response:
            return response.read()
    except urllib.error.HTTPError as error:
        if error.code == 404:
            return None
        raise


def main():
    path = sys.argv[1] if len(sys.argv) > 1 else "scripts/build_android_dolby.sh"
    with open(path, encoding="utf-8") as handle:
        text = handle.read()

    pinned = REVISION.search(text)
    checksum = CHECKSUM.search(text)
    if not pinned or not checksum:
        sys.exit(f"{path}: the revision or checksum line was not found, "
                 "the script changed, so this step has to be updated")
    current = pinned.group(1)

    if download(current) is not None:
        print(f"The pinned commit {current[:10]} can be downloaded, nothing to change.")
        return

    print(f"The pinned commit {current[:10]} no longer exists (404), "
          f"using {FALLBACK_REVISION[:10]} of the ffmpeg-6.0.1 branch.")
    data = download(FALLBACK_REVISION)
    if data is None:
        sys.exit(f"The fallback commit {FALLBACK_REVISION} is gone too (404). "
                 "Pick a commit of ferrellsl/ffmpeg-ac4 that still exists.")
    with tarfile.open(fileobj=io.BytesIO(data), mode="r:gz") as archive:
        names = archive.getnames()
    for needed in REQUIRED:
        if not any(name.endswith(needed) for name in names):
            sys.exit(f"The fallback source has no {needed}, not an AC-4 FFmpeg tree.")

    digest = hashlib.sha256(data).hexdigest()
    text = REVISION.sub(f"revision={FALLBACK_REVISION}", text, count=1)
    text = CHECKSUM.sub(lambda m: m.group(1) + digest, text, count=1)
    with open(path, "w", encoding="utf-8") as handle:
        handle.write(text)
    print(f"Pinned {FALLBACK_REVISION}, tarball sha256 {digest}")

    notice = os.path.join(os.path.dirname(os.path.abspath(path)), "..",
                          "assets", "licenses", "ffmpeg.txt")
    if os.path.isfile(notice):
        with open(notice, encoding="utf-8") as handle:
            notice_text = handle.read()
        if current in notice_text:
            with open(notice, "w", encoding="utf-8") as handle:
                handle.write(notice_text.replace(current, FALLBACK_REVISION))
            print("Updated the source link in assets/licenses/ffmpeg.txt")


if __name__ == "__main__":
    main()

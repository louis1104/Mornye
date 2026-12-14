#!/usr/bin/env python3
"""Checks the rules of CONTRIBUTING.md that a script can check.

Only what a branch adds to upstream is checked, so the project's own history
and files are never blamed. The branch is compared with the upstream main it
last merged, which is what `git diff BASE...HEAD` gives.

    python3 .github/scripts/check_rules.py --base upstream/main --head HEAD

Exit status 1 lists every broken rule, one per line, as `rule: where: why`.
"""

import argparse
import re
import subprocess
import sys

EM_DASH = chr(0x2014)

# type(scope)!: subject, as in Conventional Commits.
CONVENTIONAL = re.compile(
    r"^(feat|fix|docs|style|refactor|perf|test|build|ci|chore|revert|l10n)"
    r"(\([a-z0-9._/-]+\))?!?: \S.*$"
)

# Hand-written source files stay under about this many lines.
MAX_LINES = 800
SOURCE_SUFFIXES = (".dart", ".rs", ".kt", ".swift")
GENERATED = (".g.dart", ".freezed.dart")

# What each folder of lib/ may import, from the Codebase Map in CONTRIBUTING.md.
ANY_BUT_SCREENS = {
    "constants", "controllers", "l10n", "models", "providers", "routes",
    "services", "theme", "utils", "widgets",
}
LAYERS = {
    "providers": {"providers", "services", "models", "utils", "constants"},
    "services": {"services", "models", "utils", "constants"},
    "models": {"models", "utils"},
    "utils": {"utils", "models", "constants", "l10n"},
    "controllers": {
        "controllers", "widgets", "providers", "services", "models", "utils",
        "theme", "l10n",
    },
    "widgets": ANY_BUT_SCREENS | {"widgets"},
    "theme": {"theme", "models"},
    "l10n": {"l10n", "utils"},
    "constants": {"constants", "l10n"},
    "routes": {"routes", "services", "theme"},
}
IMPORT = re.compile(r"""^\s*(?:import|export)\s+['"]package:mornye/([^/'"]+)/""")

# "if source == 'provider-name'": extension behaviour goes through a generic
# manifest field or capability, never through a provider's name.
PROVIDER_NAMES = (
    "deezer|spotify|tidal|qobuz|amazon|apple|soundcloud|youtube|bandcamp|"
    "lastfm|last\\.fm|itunes|pitchfork|napster|musicbrainz|genius|musixmatch"
)
PROVIDER_CHECK = re.compile(
    r"""(?:(?:==|!=)\s*|\bcase\s+)['"](?:%s)['"]|['"](?:%s)['"]\s*(?:==|!=)"""
    % (PROVIDER_NAMES, PROVIDER_NAMES),
    re.IGNORECASE,
)

SECRET_LINES = [
    re.compile(r"-----BEGIN [A-Z ]*PRIVATE KEY-----"),
    re.compile(r"\bgh[pousr]_[A-Za-z0-9]{36,}\b"),
    re.compile(r"\bAKIA[0-9A-Z]{16}\b"),
    re.compile(r"\bxox[baprs]-[A-Za-z0-9-]{10,}"),
    re.compile(
        r"""(?i)\b(?:api[_-]?key|api[_-]?secret|secret|token|passphrase|password)\b"""
        r"""\s*[:=]\s*['"][A-Za-z0-9/+_=-]{20,}['"]"""
    ),
]
SECRET_FILES = re.compile(
    r"(^|/)(key\.properties|google-services\.json|GoogleService-Info\.plist|\.env(\..*)?)$"
    r"|\.(jks|keystore|p12|pfx|pem|mobileprovision)$"
)

TRANSLATION = re.compile(r"^lib/l10n/arb/app_(?!en\.arb$)[^/]+\.arb$")


def git(*args):
    return subprocess.run(
        ["git", *args], check=True, capture_output=True, text=True
    ).stdout


def added_lines(base, head):
    """(path, line number, text) for every line the branch adds."""
    out = git("diff", "-U0", "--no-color", "--no-renames", f"{base}...{head}")
    path, number = None, 0
    for line in out.splitlines():
        if line.startswith("+++ "):
            path = line[6:] if line.startswith("+++ b/") else None
        elif line.startswith("@@"):
            match = re.match(r"@@ -\S+ \+(\d+)", line)
            number = int(match.group(1)) if match else 0
        elif line.startswith("+") and path:
            yield path, number, line[1:]
            number += 1


def changed_files(base, head):
    """{path: status letter} for A, M, D."""
    files = {}
    out = git("diff", "--name-status", "--no-renames", f"{base}...{head}")
    for line in out.splitlines():
        status, _, path = line.partition("\t")
        files[path] = status[0]
    return files


def check_commits(base, head, fail):
    for sha in git("rev-list", "--no-merges", f"{base}..{head}").split():
        message = git("show", "-s", "--format=%B", sha)
        subject = message.splitlines()[0] if message.strip() else ""
        short = sha[:8]
        if not CONVENTIONAL.match(subject):
            fail("commit message", short,
                 f"'{subject}' is not 'type(scope): subject' (Conventional Commits)")
        if EM_DASH in message:
            fail("no em dash", short, "the commit message has an em dash")


def check_lines(base, head, fail):
    for path, number, text in added_lines(base, head):
        where = f"{path}:{number}"
        if EM_DASH in text:
            fail("no em dash", where, "use a comma, colon or full stop")
        for pattern in SECRET_LINES:
            if pattern.search(text):
                fail("no credentials", where, "this looks like a secret")
                break
        if path.startswith("lib/") and path.endswith(".dart") \
                and PROVIDER_CHECK.search(text):
            fail("no provider names", where,
                 "declare it in a manifest field or capability, not by name")


def check_files(base, head, fail):
    files = changed_files(base, head)
    for path, status in sorted(files.items()):
        if status != "D" and SECRET_FILES.search(path):
            fail("no credentials", path, "a signing, key or environment file")
        if TRANSLATION.match(path):
            fail("english strings only", path,
                 "translations come from Crowdin; add strings to app_en.arb")
        if status != "A":
            continue
        if path.endswith(SOURCE_SUFFIXES) and not path.endswith(GENERATED) \
                and "/app_localizations" not in path:
            lines = len(git("show", f"{head}:{path}").splitlines())
            if lines > MAX_LINES:
                fail("file length", path,
                     f"{lines} lines, keep hand-written files under about {MAX_LINES}")
        layer = re.match(r"^lib/([^/]+)/", path)
        if layer and path.endswith(".dart") and layer.group(1) in LAYERS:
            allowed = LAYERS[layer.group(1)]
            body = git("show", f"{head}:{path}")
            for number, line in enumerate(body.splitlines(), 1):
                found = IMPORT.match(line)
                if found and found.group(1) not in allowed:
                    fail("import direction", f"{path}:{number}",
                         f"lib/{layer.group(1)}/ may not import lib/{found.group(1)}/")
    # A model that is serialised needs its generated file regenerated.
    for path, status in files.items():
        if status == "D" or not re.match(r"^lib/models/[^/]+\.dart$", path) \
                or path.endswith(GENERATED):
            continue
        if "@JsonSerializable" in git("show", f"{head}:{path}"):
            generated = path[:-5] + ".g.dart"
            if files.get(generated) is None:
                fail("generated code", path,
                     f"changed, but {generated} was not regenerated (build_runner)")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--base", default="upstream/main")
    parser.add_argument("--head", default="HEAD")
    args = parser.parse_args()

    failures = []

    def fail(rule, where, why):
        failures.append(f"{rule}: {where}: {why}")

    check_commits(args.base, args.head, fail)
    check_lines(args.base, args.head, fail)
    check_files(args.base, args.head, fail)

    if failures:
        print(f"{len(failures)} rule(s) broken:")
        for failure in failures:
            print(f"  {failure}")
        return 1
    print("All checked rules hold: commit messages, em dashes, credentials, "
          "provider names, file length, import direction, English strings, "
          "generated code.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

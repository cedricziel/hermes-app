import argparse
import pathlib
import re
import subprocess
import sys


PROVENANCE = "openrpc/HERMES_REF"
CONTRACT = "openrpc/hermes-gateway.openrpc.json"
OUTCOMES = ("success", "failure", "cancelled", "skipped", "unavailable")


def resolve(root):
    """Return the pinned hermes-agent commit; reject a missing or invalid one."""
    value = (root / PROVENANCE).read_text(encoding="utf-8").rstrip()
    if not re.fullmatch(r"[0-9a-fA-F]{40}", value):
        raise ValueError(f"{PROVENANCE} must contain a 40-character hexadecimal SHA")
    return value.lower()


def changes(root):
    """Return update flags only after the committed source ref is valid."""
    resolve(root)
    result = subprocess.run(
        ["git", "-C", str(root), "diff", "--name-only", "HEAD", "--",
         CONTRACT, PROVENANCE],
        check=True, capture_output=True, text=True,
    )
    paths = set(result.stdout.splitlines())
    return {
        "changed": bool(paths),
        "gateway_changed": CONTRACT in paths,
        "provenance_changed": PROVENANCE in paths,
    }


def summary(root, outcomes):
    """Render public provenance and fixed CI outcomes without test content."""
    try:
        sha = resolve(root)
    except (OSError, UnicodeError, ValueError):
        sha = "unavailable"
    rows = [
        ("Resolved Hermes SHA", sha),
        ("Provenance", outcomes.provenance),
        ("Backend download", outcomes.download),
        ("Backend install", outcomes.install),
        ("Backend start", outcomes.start),
        ("Contract suite", outcomes.tests),
        ("Backend cleanup", outcomes.cleanup),
        ("HERMES_DEV_MODEL_CALLS", "unset"),
        ("HERMES_DEV_TELEGRAM_PAIRING", "unset"),
    ]
    return "\n".join([
        "## Advisory backend contract", "", "| Evidence | Result |",
        "| --- | --- |", *(f"| {name} | {value} |" for name, value in rows),
        "", "Free loopback scripted-model turns are included in the contract suite.",
        "Paid-provider and external Telegram pairing scenarios are deliberately skipped.",
        "Setup failure or skipped tests provide no passing compatibility evidence.",
    ])


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("command", choices=("resolve", "changes", "summary"))
    parser.add_argument("--root", type=pathlib.Path,
                        default=pathlib.Path(__file__).resolve().parents[1])
    for name in ("provenance", "download", "install", "start", "tests", "cleanup"):
        parser.add_argument(f"--{name}", choices=OUTCOMES, default="unavailable")
    args = parser.parse_args()
    try:
        if args.command == "resolve":
            print(resolve(args.root))
        elif args.command == "changes":
            for name, value in changes(args.root).items():
                print(f"{name}={str(value).lower()}")
        else:
            print(summary(args.root, args))
    except (OSError, UnicodeError, ValueError, subprocess.CalledProcessError) as error:
        print(f"Hermes contracts: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

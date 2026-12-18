#!/usr/bin/env python3

import argparse
import sys
from pathlib import Path


SOURCE_TYPES = {
    "VERILOG_FILE",
    "SYSTEMVERILOG_FILE",
}


def unique(items):
    """Remove duplicates while preserving order."""
    return list(dict.fromkeys(items))


def read_assignments(filename):
    """Read Quartus assignments from a TSV file."""
    assignments = []

    with filename.open(encoding="utf-8") as f:
        for lineno, line in enumerate(f, 1):
            line = line.rstrip("\r\n")

            if not line:
                continue

            try:
                kind, value = line.split("\t", 1)
            except ValueError:
                raise ValueError(
                    f"{filename}:{lineno}: Invalid assignment"
                )

            assignments.append((kind, value))

    return assignments


def resolve_path(root, value):
    """Resolve a Quartus path relative to the project."""
    path = Path(value).expanduser()

    if not path.is_absolute():
        path = root / path

    return path.resolve()


def quote_argument(value):
    """Quote an argument for a slang command file."""
    if any(c in value for c in ('"', "\n", "\r")):
        raise ValueError(f"Unsupported character in argument: {value!r}")

    if any(c.isspace() for c in value):
        return f'"{value}"'

    return value


def generate_filelist(assignments, root):
    """Convert Quartus assignments to slang arguments."""

    sources = []
    includes = []
    defines = []
    missing = []

    for kind, value in assignments:

        if kind in SOURCE_TYPES:
            path = resolve_path(root, value)

            if not path.is_file():
                missing.append(path)

            sources.append(str(path))

        elif kind == "SEARCH_PATH":
            path = resolve_path(root, value)

            if not path.is_dir():
                missing.append(path)

            includes.append(str(path))

        elif kind == "VERILOG_MACRO":
            defines.append(value)

    sources = unique(sources)
    includes = unique(includes)
    defines = unique(defines)

    lines = [
        "# Generated from Quartus project assignments",
        "# Do not edit manually",
        "",
    ]

    for path in includes:
        lines.append(quote_argument(f"+incdir+{path}"))

    for definition in defines:
        lines.append(quote_argument(f"+define+{definition}"))

    if includes or defines:
        lines.append("")

    for path in sources:
        lines.append(quote_argument(path))

    lines.append("")

    return "\n".join(lines), missing, len(sources)


def write_if_changed(filename, content):
    """Write only when the generated content changes."""

    if filename.exists():
        if filename.read_text(encoding="utf-8") == content:
            return False

    filename.parent.mkdir(parents=True, exist_ok=True)
    filename.write_text(content, encoding="utf-8")

    return True


def main():
    parser = argparse.ArgumentParser(
        description="Generate slang file list from Quartus assignments"
    )

    parser.add_argument(
        "input",
        type=Path,
        help="Quartus TSV assignment file"
    )

    parser.add_argument(
        "-o", "--output",
        type=Path,
        default=Path(".slang/quartus.f"),
        help="Output slang file list"
    )

    parser.add_argument(
        "--project-dir",
        type=Path,
        default=Path("."),
        help="Quartus project directory"
    )

    args = parser.parse_args()

    root = args.project_dir.resolve()

    assignments = read_assignments(args.input)

    content, missing, count = generate_filelist(
        assignments,
        root
    )

    if missing:
        for path in unique(missing):
            print(f"Warning: Missing path: {path}", file=sys.stderr)

    changed = write_if_changed(args.output, content)

    status = "Updated" if changed else "Unchanged"

    print(f"{status}: {args.output}")
    print(f"Sources: {count}")

    return 0


if __name__ == "__main__":
    sys.exit(main())
    
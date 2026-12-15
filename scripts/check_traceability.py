#!/usr/bin/env python3
"""Traceability Matrix and Acceptance Criteria Consistency Checker.

Validates that:
1. All functional requirements (FR1–FR25) in docs/requirements/functional-requirements.md
   exist as rows in docs/traceability-matrix.md.
2. All non-functional requirements (NFR1–NFR9) in docs/requirements/non-functional-requirements.md
   exist as rows in docs/traceability-matrix.md.
3. The traceability matrix follows the expected column schema (10 columns).
4. Every acceptance criterion in docs/requirements/acceptance-criteria.md has a
   Test Reference that is an existing repository path or an explicit manual /
   inspection marker (never TBD).
5. Scans matrix test reference paths and reports any missing files.
"""

from __future__ import annotations

import re
import sys
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
DOCS_DIR = REPO_ROOT / "docs"
FR_FILE = DOCS_DIR / "requirements" / "functional-requirements.md"
NFR_FILE = DOCS_DIR / "requirements" / "non-functional-requirements.md"
AC_FILE = DOCS_DIR / "requirements" / "acceptance-criteria.md"
MATRIX_FILE = DOCS_DIR / "traceability-matrix.md"

EXPECTED_COLUMNS = [
    "ID",
    "Type",
    "Title",
    "Tier/Component or Category",
    "Related Architecture",
    "Implementation",
    "Acceptance Criteria",
    "Test Reference",
    "Tracked by (Issue)",
    "Status",
]

REPO_PATH_PATTERN = re.compile(
    r"[`']((?:tests|infrastructure|docs|frontend|backend|scripts|\.github/workflows)/[^`']+)[`']"
)
MANUAL_OR_INSPECTION_PATTERN = re.compile(r"\b(?:manual\s+inspection|inspection)\b", re.IGNORECASE)
TBD_PATTERN = re.compile(r"\btbd\b", re.IGNORECASE)


def extract_section_ids(file_path: Path, prefix: str) -> list[str]:
    """Extract requirement IDs (e.g. FR1, NFR1) from header patterns."""
    if not file_path.is_file():
        raise FileNotFoundError(f"Missing requirements file: {file_path}")

    content = file_path.read_text(encoding="utf-8")
    pattern = rf"^###\s+({prefix}\d+):"
    return re.findall(pattern, content, flags=re.MULTILINE)


def parse_acceptance_criteria(ac_path: Path) -> dict[str, str]:
    """Parse each ### AC-... section and return {ac_id: test_reference}."""
    if not ac_path.is_file():
        raise FileNotFoundError(f"Missing acceptance criteria file: {ac_path}")

    content = ac_path.read_text(encoding="utf-8")
    ac_refs: dict[str, str] = {}
    current_id: str | None = None

    for line in content.splitlines():
        heading_match = re.match(r"^###\s+(AC-[A-Z0-9-]+):", line.strip())
        if heading_match:
            current_id = heading_match.group(1)
            ac_refs[current_id] = ""
            continue
        if line.startswith("## "):
            current_id = None
            continue
        if current_id is not None:
            ref_match = re.match(r"^-\s+\*\*Test Reference:\*\*\s*(.+)$", line.strip())
            if ref_match:
                ac_refs[current_id] = ref_match.group(1).strip()

    return ac_refs


def validate_acceptance_criteria(ac_path: Path, repo_root: Path = REPO_ROOT) -> list[str]:
    """Return error messages for invalid or missing AC test references."""
    errors: list[str] = []
    ac_refs = parse_acceptance_criteria(ac_path)

    if not ac_refs:
        errors.append(f"No acceptance criteria sections found in {ac_path}.")
        return errors

    for ac_id, test_ref in ac_refs.items():
        if not test_ref:
            errors.append(f"[{ac_id}] Missing Test Reference in {ac_path.name}.")
            continue
        if TBD_PATTERN.search(test_ref):
            errors.append(f"[{ac_id}] Unresolved TBD in Test Reference: {test_ref}")
            continue

        paths = REPO_PATH_PATTERN.findall(test_ref)
        has_manual_marker = bool(MANUAL_OR_INSPECTION_PATTERN.search(test_ref))

        if not paths and not has_manual_marker:
            errors.append(
                f"[{ac_id}] Test Reference must cite an existing path or explicit "
                f"manual/inspection marker: {test_ref}"
            )
            continue

        for rel_path in paths:
            if not (repo_root / rel_path).exists():
                errors.append(f"[{ac_id}] Referenced path does not exist: {rel_path}")

    return errors


def parse_traceability_matrix(matrix_path: Path) -> tuple[list[str], dict[str, dict[str, str]]]:
    """Parse the markdown table in docs/traceability-matrix.md."""
    if not matrix_path.is_file():
        raise FileNotFoundError(f"Missing matrix file: {matrix_path}")

    content = matrix_path.read_text(encoding="utf-8")
    table_lines = [
        line.strip()
        for line in content.splitlines()
        if line.strip().startswith("|") and not line.strip().startswith("|---")
    ]

    if not table_lines:
        raise ValueError("No table found in traceability matrix file.")

    header_line = table_lines[0]
    headers = [col.strip() for col in header_line.split("|")[1:-1]]

    rows: dict[str, dict[str, str]] = {}
    for line in table_lines[1:]:
        cols = [col.strip() for col in line.split("|")[1:-1]]
        if len(cols) != len(headers):
            continue
        row_dict = dict(zip(headers, cols))
        raw_id = row_dict.get("ID", "")
        link_match = re.match(r"^\[([^\]]+)\]\([^)]+\)$", raw_id)
        req_id = link_match.group(1).strip() if link_match else raw_id
        if req_id and req_id.startswith(("FR", "NFR")):
            rows[req_id] = row_dict

    return headers, rows


def check_traceability() -> int:
    """Run all validation checks and return exit code (0 for success)."""
    errors: list[str] = []
    warnings: list[str] = []

    print("Checking Requirements Traceability Matrix consistency...")

    # 1. Extract IDs from requirements documents
    fr_ids = extract_section_ids(FR_FILE, "FR")
    nfr_ids = extract_section_ids(NFR_FILE, "NFR")
    all_doc_ids = fr_ids + nfr_ids

    print(f"Found {len(fr_ids)} FRs in {FR_FILE.relative_to(REPO_ROOT)}")
    print(f"Found {len(nfr_ids)} NFRs in {NFR_FILE.relative_to(REPO_ROOT)}")

    # 2. Parse matrix table
    headers, matrix_rows = parse_traceability_matrix(MATRIX_FILE)
    print(f"Found {len(matrix_rows)} requirement rows in {MATRIX_FILE.relative_to(REPO_ROOT)}")

    if headers != EXPECTED_COLUMNS:
        errors.append(
            f"Matrix header mismatch.\nExpected: {EXPECTED_COLUMNS}\nFound:    {headers}"
        )

    for req_id in all_doc_ids:
        if req_id not in matrix_rows:
            errors.append(
                f"Requirement {req_id} is defined in requirements docs but missing in traceability matrix."
            )

    for matrix_id in matrix_rows:
        if matrix_id not in all_doc_ids:
            errors.append(
                f"Requirement {matrix_id} exists in matrix but is not defined in requirements docs."
            )

    # 3. Validate acceptance-criteria.md test references
    print(f"\nAuditing acceptance criteria in {AC_FILE.relative_to(REPO_ROOT)}...")
    ac_refs = parse_acceptance_criteria(AC_FILE)
    print(f"Found {len(ac_refs)} acceptance criteria in {AC_FILE.relative_to(REPO_ROOT)}")
    errors.extend(validate_acceptance_criteria(AC_FILE, REPO_ROOT))

    # 4. Check matrix test reference paths
    print("\nAuditing matrix test references...")
    test_path_pattern = re.compile(r"[`'](tests/[^`']+|\.github/workflows/[^`']+)[`']")

    for req_id, row in sorted(
        matrix_rows.items(),
        key=lambda x: (x[0][:3], int(x[0][3:]) if x[0][3:].isdigit() else 0),
    ):
        test_ref = row.get("Test Reference", "")
        for rel_path in test_path_pattern.findall(test_ref):
            if not (REPO_ROOT / rel_path).exists():
                warnings.append(
                    f"[{req_id}] Referenced test/workflow file does not exist: {rel_path}"
                )

    print("\n" + "=" * 60)
    print("TRACEABILITY CHECK SUMMARY")
    print("=" * 60)

    if errors:
        print(f"FAILED: {len(errors)} error(s) found:")
        for err in errors:
            print(f"  - {err}")
    else:
        print("OK: All FRs and NFRs are synchronized with the traceability matrix.")
        print(f"OK: Schema columns verified ({len(headers)} columns).")
        print(f"OK: All {len(ac_refs)} acceptance criteria references validated.")

    if warnings:
        print(f"\nWARNINGS: {len(warnings)} open gap(s):")
        for warn in warnings:
            print(f"  - {warn}")

    print("=" * 60)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(check_traceability())

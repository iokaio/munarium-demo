# SPDX-License-Identifier: Apache-2.0
import pytest

from time_slice_demo.evidence import EvidencePointer, evidence_pointers

HASH = "sha256:" + "a" * 64


def test_reads_matrix_markdown_in_section_order() -> None:
    first = f"## stations\r\nEvidence: ev-a1  \r\nLogical result hash: {HASH}  \r\n"
    second = f"## orders\nEvidence: ev-b2\nLogical result hash: {HASH}\n"
    assert evidence_pointers(first + second) == [
        EvidencePointer("ev-a1", HASH),
        EvidencePointer("ev-b2", HASH),
    ]


def test_refuses_missing_hash_and_duplicate_id() -> None:
    section = f"Evidence: ev-a1\nLogical result hash: {HASH}\n"
    with pytest.raises(ValueError, match="malformed"):
        evidence_pointers(section + "Evidence: ev-b2\n")
    with pytest.raises(ValueError, match="reuses"):
        evidence_pointers(section + section)

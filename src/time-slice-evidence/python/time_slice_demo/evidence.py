# SPDX-License-Identifier: Apache-2.0
"""Read the evidence pointers published in Matrix's Markdown."""

import re
from dataclasses import dataclass

_PROVENANCE = re.compile(
    r"^Evidence: (ev-[a-z0-9]+)[ \t]*\r?\n"
    r"Logical result hash: (sha256:[a-f0-9]{64})[ \t]*\r?$",
    re.MULTILINE,
)


@dataclass(frozen=True)
class EvidencePointer:
    evidence_id: str
    logical_result_hash: str


def evidence_pointers(markdown: str) -> list[EvidencePointer]:
    """Keep pairs in published section order and reject incomplete provenance."""
    pointers = [
        EvidencePointer(*match.groups()) for match in _PROVENANCE.finditer(markdown)
    ]
    labels = re.findall(r"^(?:Evidence|Logical result hash):", markdown, re.MULTILINE)
    if not pointers or len(labels) != 2 * len(pointers):
        raise ValueError("Markdown has missing or malformed sealed evidence provenance")
    if len({pointer.evidence_id for pointer in pointers}) != len(pointers):
        raise ValueError("Markdown reuses a sealed evidence ID")
    return pointers

# SPDX-License-Identifier: Apache-2.0
"""Queue a dated capture once and inspect its resulting publication."""

import time
from datetime import date

from munarium_matrix import MatrixClient, MatrixError, QueryDocumentSlice  # type: ignore[import-untyped]


def capture_slice(
    matrix: MatrixClient,
    name: str,
    date_to_capture: date,
    expected_refusal: str | None = None,
    prior_publication: str | None = None,
) -> QueryDocumentSlice | None:
    try:
        accepted = matrix.run_query_document(name, date_to_capture)
    except MatrixError as error:
        if expected_refusal is not None and error.code == expected_refusal:
            return None
        raise
    if accepted.accepted != 1 or len(accepted.jobs) != 1:
        raise RuntimeError(f"Expected one accepted job for {name} on {date_to_capture}")

    deadline = time.monotonic() + 180
    while time.monotonic() < deadline:
        for status in matrix.query_document_slices(name):
            if status.slice != date_to_capture or status.job_id != accepted.jobs[0]:
                continue
            if status.state == "failed":
                code = status.refusal.code if status.refusal else None
                published_as_expected = (
                    not status.published
                    if prior_publication is None
                    else status.published and status.path == prior_publication
                )
                if (
                    expected_refusal is not None
                    and code == expected_refusal
                    and published_as_expected
                ):
                    return None
                raise RuntimeError(
                    f"Capture {name} on {date_to_capture} failed with {code}"
                )
            if status.state == "done" and status.published and status.path:
                if expected_refusal is not None:
                    raise RuntimeError(f"Capture unexpectedly published {status.path}")
                return status
        time.sleep(1)
    raise TimeoutError(f"Capture {name} on {date_to_capture} did not finish")

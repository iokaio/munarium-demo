// SPDX-License-Identifier: Apache-2.0
use std::collections::HashSet;

use anyhow::{Result, ensure};
use regex::Regex;

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct EvidencePointer {
    pub evidence_id: String,
    pub logical_result_hash: String,
}

pub fn evidence_pointers(markdown: &str) -> Result<Vec<EvidencePointer>> {
    let provenance = Regex::new(concat!(
        r"(?m)^Evidence: (ev-[a-z0-9]+)[ \t]*\r?\n",
        r"Logical result hash: (sha256:[a-f0-9]{64})[ \t]*\r?$"
    ))?;
    let pointers: Vec<_> = provenance
        .captures_iter(markdown)
        .map(|captures| {
            let (_, [evidence_id, logical_result_hash]) = captures.extract();
            EvidencePointer {
                evidence_id: evidence_id.to_owned(),
                logical_result_hash: logical_result_hash.to_owned(),
            }
        })
        .collect();
    let labels = Regex::new(r"(?m)^(?:Evidence|Logical result hash):")?;
    ensure!(
        !pointers.is_empty() && labels.find_iter(markdown).count() == 2 * pointers.len(),
        "Markdown has missing or malformed sealed evidence provenance"
    );
    let ids: HashSet<_> = pointers
        .iter()
        .map(|pointer| &pointer.evidence_id)
        .collect();
    ensure!(
        ids.len() == pointers.len(),
        "Markdown reuses a sealed evidence ID"
    );
    Ok(pointers)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn reads_matrix_markdown_and_rejects_incomplete_or_duplicate_pointers() {
        let hash = format!("sha256:{}", "a".repeat(64));
        let section = format!("Evidence: ev-a1  \r\nLogical result hash: {hash}  \r\n");
        assert_eq!(
            evidence_pointers(&section).unwrap(),
            vec![EvidencePointer {
                evidence_id: "ev-a1".into(),
                logical_result_hash: hash,
            }]
        );
        assert!(evidence_pointers(&format!("{section}Evidence: ev-b2\n")).is_err());
        assert!(evidence_pointers(&section.repeat(2)).is_err());
    }
}

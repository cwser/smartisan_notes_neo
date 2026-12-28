use similar::{ChangeTag, TextDiff};

#[derive(Debug, Clone, PartialEq, Eq)]
pub enum MergeOutcome {
    Clean(String),
    Conflict {
        primary: String,
        remote_copy: String,
    },
}

pub fn three_way_merge(base: &str, local: &str, remote: &str) -> MergeOutcome {
    if local == remote {
        return MergeOutcome::Clean(local.to_string());
    }
    if local == base {
        return MergeOutcome::Clean(remote.to_string());
    }
    if remote == base {
        return MergeOutcome::Clean(local.to_string());
    }

    let base_lines: Vec<&str> = base.lines().collect();
    let local_edits = collect_edits(base, local);
    let remote_edits = collect_edits(base, remote);

    for le in &local_edits {
        for re in &remote_edits {
            if ranges_overlap(le.base_start, le.base_end, re.base_start, re.base_end)
                && le.replacement != re.replacement
            {
                return MergeOutcome::Conflict {
                    primary: local.to_string(),
                    remote_copy: remote.to_string(),
                };
            }
        }
    }

    let mut all_edits = Vec::with_capacity(local_edits.len() + remote_edits.len());
    all_edits.extend(local_edits);
    for re in remote_edits {
        if !all_edits.iter().any(|e| {
            e.base_start == re.base_start
                && e.base_end == re.base_end
                && e.replacement == re.replacement
        }) {
            all_edits.push(re);
        }
    }
    all_edits.sort_by_key(|e| (e.base_start, e.base_end));

    let mut merged: Vec<String> = Vec::new();
    let mut cursor = 0usize;
    for edit in all_edits {
        if edit.base_start < cursor {
            return MergeOutcome::Conflict {
                primary: local.to_string(),
                remote_copy: remote.to_string(),
            };
        }
        while cursor < edit.base_start && cursor < base_lines.len() {
            merged.push(base_lines[cursor].to_string());
            cursor += 1;
        }
        merged.extend(edit.replacement);
        cursor = edit.base_end;
    }
    while cursor < base_lines.len() {
        merged.push(base_lines[cursor].to_string());
        cursor += 1;
    }

    let mut out = merged.join("\n");
    if local.ends_with('\n') || remote.ends_with('\n') {
        out.push('\n');
    }
    MergeOutcome::Clean(out)
}

#[derive(Debug, Clone)]
struct LineEdit {
    base_start: usize,
    base_end: usize,
    replacement: Vec<String>,
}

fn collect_edits(base: &str, target: &str) -> Vec<LineEdit> {
    let diff = TextDiff::from_lines(base, target);
    let mut edits = Vec::new();
    let mut base_idx = 0usize;
    let mut cur_start: Option<usize> = None;
    let mut cur_end = 0usize;
    let mut cur_rep: Vec<String> = Vec::new();

    for change in diff.iter_all_changes() {
        match change.tag() {
            ChangeTag::Equal => {
                if let Some(s) = cur_start.take() {
                    edits.push(LineEdit {
                        base_start: s,
                        base_end: cur_end,
                        replacement: std::mem::take(&mut cur_rep),
                    });
                }
                base_idx += 1;
            }
            ChangeTag::Delete => {
                if cur_start.is_none() {
                    cur_start = Some(base_idx);
                }
                base_idx += 1;
                cur_end = base_idx;
            }
            ChangeTag::Insert => {
                if cur_start.is_none() {
                    cur_start = Some(base_idx);
                    cur_end = base_idx;
                }
                cur_rep.push(change.value().trim_end_matches('\n').to_string());
            }
        }
    }

    if let Some(s) = cur_start.take() {
        edits.push(LineEdit {
            base_start: s,
            base_end: cur_end,
            replacement: cur_rep,
        });
    }

    edits
}

fn ranges_overlap(a_start: usize, a_end: usize, b_start: usize, b_end: usize) -> bool {
    if a_start == a_end && b_start == b_end {
        return a_start == b_start;
    }
    if a_start == a_end {
        return a_start >= b_start && a_start <= b_end;
    }
    if b_start == b_end {
        return b_start >= a_start && b_start <= a_end;
    }
    a_start < b_end && b_start < a_end
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn merges_disjoint_edits_cleanly() {
        let base = "line1\nline2\nline3\nline4\n";
        let local = "line1-local\nline2\nline3\nline4\n";
        let remote = "line1\nline2\nline3\nline4-remote\n";
        assert_eq!(
            three_way_merge(base, local, remote),
            MergeOutcome::Clean("line1-local\nline2\nline3\nline4-remote\n".to_string())
        );
    }

    #[test]
    fn detects_overlapping_conflict() {
        let base = "a\nb\nc\n";
        let local = "a\nb-local\nc\n";
        let remote = "a\nb-remote\nc\n";
        assert!(matches!(
            three_way_merge(base, local, remote),
            MergeOutcome::Conflict { .. }
        ));
    }
}

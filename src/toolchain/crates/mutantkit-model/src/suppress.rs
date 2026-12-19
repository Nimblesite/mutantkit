//! Inline comment suppression parsing and matching (`[FILTER-SUPPRESS]`).

use crate::{OperatorClass, Suppression};

const DIRECTIVE: &str = "mutantkit: ignore";

/// One parsed suppression directive found in source comments.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Directive {
    /// 1-based line number of the comment itself.
    pub comment_line: usize,
    /// 1-based target line number this directive suppresses.
    pub target_line: usize,
    /// Operator id, operator class name, or `"all"`.
    pub target: String,
    /// Mandatory human reason after `--`.
    pub reason: String,
    /// Whether at least one mutant matched this directive.
    pub matched: bool,
}

fn next_code_line(
    lines: &[(&str, usize)],
    from_idx: usize,
    comment_prefix: &str,
    is_comment: &impl Fn(usize) -> bool,
) -> usize {
    for (offset, &(line, start)) in lines.iter().enumerate().skip(from_idx + 1) {
        let trimmed = line.trim_start();
        if trimmed.is_empty() || trimmed.starts_with(comment_prefix) {
            continue;
        }
        let indent = line.len() - trimmed.len();
        if !is_comment(start + indent) {
            return offset + 1;
        }
    }
    from_idx + 1
}

fn parse_directive_body(rest: &str, comment_line: usize) -> Result<(String, String), String> {
    let Some((target_raw, reason_raw)) = rest.split_once("--") else {
        return Err(format!(
            "line {comment_line}: suppression missing mandatory `-- <reason>`"
        ));
    };
    let target = target_raw.trim();
    let reason = reason_raw.trim();
    if target.is_empty() || reason.is_empty() {
        return Err(format!(
            "line {comment_line}: suppression requires both target and `-- <reason>`"
        ));
    }
    Ok((target.to_owned(), reason.to_owned()))
}

fn directive_at<'a>(
    line: &'a str,
    line_start: usize,
    comment_prefix: &str,
    is_comment: &impl Fn(usize) -> bool,
) -> Option<(usize, &'a str)> {
    line.match_indices(comment_prefix)
        .map(|(pos, _)| pos)
        .find(|&pos| is_comment(line_start + pos))
        .and_then(|pos| {
            let comment = line[pos + comment_prefix.len()..].trim();
            comment
                .strip_prefix(DIRECTIVE)
                .and_then(|rest| (rest.is_empty() || rest.starts_with(char::is_whitespace)).then_some(rest))
                .map(|rest| (pos, rest))
        })
}

/// Extract all `mutantkit: ignore <target> -- <reason>` directives from the comments of a file.
/// `is_comment` says whether the byte at an offset lies in a comment, so text in strings is ignored.
///
/// # Errors
/// Returns an error naming the line number when a directive lacks a target or reason.
pub fn parse_suppressions(
    source: &str,
    comment_prefix: &str,
    is_comment: impl Fn(usize) -> bool,
) -> Result<Vec<Directive>, String> {
    let mut lines = Vec::new();
    let mut line_start = 0;
    for raw_line in source.split_inclusive('\n') {
        let trimmed = raw_line.trim_end_matches(['\r', '\n']);
        lines.push((trimmed, line_start));
        line_start += raw_line.len();
    }
    let mut directives = Vec::new();
    for (idx, &(line, start)) in lines.iter().enumerate() {
        if let Some((pos, rest)) = directive_at(line, start, comment_prefix, &is_comment) {
            let (target, reason) = parse_directive_body(rest, idx + 1)?;
            let on_own_line = line[..pos].trim().is_empty();
            let target_line = if on_own_line {
                next_code_line(&lines, idx, comment_prefix, &is_comment)
            } else {
                idx + 1
            };
            directives.push(Directive {
                comment_line: idx + 1,
                target_line,
                target,
                reason,
                matched: false,
            });
        }
    }
    Ok(directives)
}

fn class_slug(category: &OperatorClass) -> String {
    let dbg = format!("{category:?}");
    dbg.split('(').next().unwrap_or(&dbg).to_ascii_lowercase()
}

/// Match a mutant spanning `start_line..=end_line` against parsed directives.
pub fn match_suppression(
    directives: &mut [Directive],
    start_line: usize,
    end_line: usize,
    operator_id: &str,
    category: &OperatorClass,
) -> Option<Suppression> {
    let slug = class_slug(category);
    for dir in directives.iter_mut() {
        if dir.target_line < start_line || dir.target_line > end_line {
            continue;
        }
        let target_lc = dir.target.to_ascii_lowercase();
        if dir.target == operator_id || target_lc == slug || target_lc == "all" {
            dir.matched = true;
            return Some(Suppression {
                reason: dir.reason.clone(),
                by: "comment".to_owned(),
            });
        }
    }
    None
}

/// Refuse any suppression directive that matched zero mutants (`[FILTER-SUPPRESS]`).
///
/// # Errors
/// Returns an error naming the first unused suppression line and target.
pub fn ensure_all_matched(file: &str, directives: &[Directive]) -> Result<(), String> {
    for dir in directives {
        if !dir.matched {
            return Err(format!(
                "{file}:{}: unused suppression for '{}'",
                dir.comment_line, dir.target
            ));
        }
    }
    Ok(())
}

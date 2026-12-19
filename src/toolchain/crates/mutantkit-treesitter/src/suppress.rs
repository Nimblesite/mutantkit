//! Inline comment suppression parsing and matching (`[FILTER-SUPPRESS]`).

use mutantkit_model::{OperatorClass, Suppression};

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

fn next_code_line(lines: &[&str], from_idx: usize) -> usize {
    for (offset, line) in lines.iter().enumerate().skip(from_idx + 1) {
        if !line.trim().is_empty() {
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

/// Extract all `mutantkit: ignore <target> -- <reason>` directives from a source file.
///
/// # Errors
/// Returns an error naming the line number when a directive lacks a target or reason.
pub fn parse_suppressions(source: &str, comment_prefix: &str) -> Result<Vec<Directive>, String> {
    let lines: Vec<&str> = source.lines().collect();
    let mut directives = Vec::new();
    for (idx, line) in lines.iter().enumerate() {
        let Some(pos) = line.find(comment_prefix) else {
            continue;
        };
        let comment = line[pos + comment_prefix.len()..].trim();
        let Some(rest) = comment.strip_prefix(DIRECTIVE) else {
            continue;
        };
        let comment_line = idx + 1;
        let (target, reason) = parse_directive_body(rest, comment_line)?;
        let before = line[..pos].trim();
        let target_line = if before.is_empty() {
            next_code_line(&lines, idx)
        } else {
            comment_line
        };
        directives.push(Directive {
            comment_line,
            target_line,
            target,
            reason,
            matched: false,
        });
    }
    Ok(directives)
}

fn class_slug(category: &OperatorClass) -> String {
    let dbg = format!("{category:?}");
    dbg.split('(').next().unwrap_or(&dbg).to_ascii_lowercase()
}

/// Match a mutant at `line` against parsed directives, marking the matched directive as used.
pub fn match_suppression(
    directives: &mut [Directive],
    line: usize,
    operator_id: &str,
    category: &OperatorClass,
) -> Option<Suppression> {
    let slug = class_slug(category);
    for dir in directives.iter_mut() {
        if dir.target_line != line {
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

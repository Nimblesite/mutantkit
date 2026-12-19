//! Osprey `--ast-json` execution, AST walking, comment spans, and enclosing declaration ranges.

use std::path::Path;
use std::process::Command;

use serde_json::Value;

/// Unit of `position.column` reported by `osprey --ast-json`.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum ColumnUnit {
    /// 0-based UTF-8 byte offset within the line (`--flavor default`, and all `comments[]`).
    Bytes,
    /// 0-based Unicode scalar (`char`) offset within the line (`--flavor ml` AST nodes).
    Chars,
}

/// Return the `Binary.position.column` unit emitted by pinned Osprey 0.47.0 for `flavor`.
#[must_use]
pub fn binary_column_unit(flavor: &str) -> ColumnUnit {
    match flavor {
        "ml" => ColumnUnit::Chars,
        _ => ColumnUnit::Bytes,
    }
}

/// One `Binary` operator node extracted from `--ast-json`.
#[derive(Debug, Clone, PartialEq, Eq, PartialOrd, Ord)]
pub struct BinarySite {
    /// 1-based line number from `position.line`.
    pub line: usize,
    /// 0-based column from `position.column` (unit determined by `binary_column_unit`).
    pub column: usize,
    /// Operator token reported by the compiler (`+`, `<=`, `&&`, ...).
    pub op: String,
}

/// Parsed compiler output for one source file.
pub struct ParsedAst {
    /// Sorted unique `Binary` operator sites in the user's source tree.
    pub binaries: Vec<BinarySite>,
    /// Top-level declaration byte ranges for `[MODEL-MUTANT-ID]`.
    pub enclosing: Vec<(usize, usize)>,
    /// Byte ranges of every comment reported by the compiler (`[FILTER-SUPPRESS]`).
    pub comment_ranges: Vec<(usize, usize)>,
}

/// Compute the starting byte offset of each 1-based line in `bytes`.
#[must_use]
pub fn line_start_offsets(bytes: &[u8]) -> Vec<usize> {
    let mut starts = vec![0];
    for (idx, &byte) in bytes.iter().enumerate() {
        if byte == b'\n' {
            starts.push(idx.saturating_add(1));
        }
    }
    starts
}

/// Resolve a 1-based `line` and 0-based `column` (in `unit`) to an absolute UTF-8 byte offset on
/// that line. Returns `None` if out of bounds or not on a UTF-8 character boundary.
#[must_use]
pub fn position_to_byte(
    source: &str,
    line_starts: &[usize],
    line: usize,
    column: usize,
    unit: ColumnUnit,
) -> Option<usize> {
    let idx = line.checked_sub(1)?;
    let line_start = *line_starts.get(idx)?;
    let line_end = line_starts.get(idx + 1).copied().unwrap_or(source.len());
    let line_str = source.get(line_start..line_end)?;
    let rel = match unit {
        ColumnUnit::Bytes => {
            (column <= line_str.len() && line_str.is_char_boundary(column)).then_some(column)?
        }
        ColumnUnit::Chars => line_str.char_indices().nth(column).map(|(b, _)| b)?,
    };
    line_start.checked_add(rel)
}

fn read_line_col(obj: &Value, rel_path: &str) -> Result<(usize, usize), String> {
    let line = obj
        .get("line")
        .and_then(Value::as_u64)
        .and_then(|n| usize::try_from(n).ok())
        .ok_or_else(|| format!("invalid position.line in --ast-json for '{rel_path}'"))?;
    let column = obj
        .get("column")
        .and_then(Value::as_u64)
        .and_then(|n| usize::try_from(n).ok())
        .ok_or_else(|| format!("invalid position.column in --ast-json for '{rel_path}'"))?;
    Ok((line, column))
}

fn walk_binaries(node: &Value, rel_path: &str, out: &mut Vec<BinarySite>) -> Result<(), String> {
    match node {
        Value::Object(map) => {
            if map.get("kind").and_then(Value::as_str) == Some("Binary")
                && let Some(pos) = map.get("position")
                && let Some(op) = map.get("op").and_then(Value::as_str)
            {
                let (line, column) = read_line_col(pos, rel_path)?;
                out.push(BinarySite { line, column, op: op.to_owned() });
            }
            for value in map.values() {
                walk_binaries(value, rel_path, out)?;
            }
        }
        Value::Array(items) => {
            for item in items {
                walk_binaries(item, rel_path, out)?;
            }
        }
        _ => {}
    }
    Ok(())
}

fn trim_trailing_comments(
    source: &str,
    start: usize,
    mut end: usize,
    comments: &[(usize, usize)],
) -> usize {
    while let Some(slice) = source.get(start..end) {
        end = start.saturating_add(slice.trim_end().len());
        let Some(&(cs, _)) = comments
            .iter()
            .find(|&&(cs, ce)| cs >= start && cs < end && end <= ce)
        else {
            break;
        };
        end = cs;
    }
    end
}

fn collect_enclosing(
    program: &Value,
    rel_path: &str,
    source: &str,
    line_starts: &[usize],
    comments: &[(usize, usize)],
) -> Result<Vec<(usize, usize)>, String> {
    let mut decl_starts = Vec::new();
    for stmt in program.get("statements").and_then(Value::as_array).into_iter().flatten() {
        if let Some(pos) = stmt.get("position") {
            let (line, _) = read_line_col(pos, rel_path)?;
            let start = line
                .checked_sub(1)
                .and_then(|idx| line_starts.get(idx).copied())
                .ok_or_else(|| {
                    format!("statement line {line} out of range in --ast-json for '{rel_path}'")
                })?;
            decl_starts.push(start);
        }
    }
    decl_starts.sort_unstable();
    decl_starts.dedup();
    Ok(decl_starts
        .iter()
        .enumerate()
        .map(|(idx, &start)| {
            let raw_end = decl_starts.get(idx + 1).copied().unwrap_or(source.len());
            (start, trim_trailing_comments(source, start, raw_end, comments))
        })
        .collect())
}

fn collect_comments(
    comments: &Value,
    rel_path: &str,
    source: &str,
    line_starts: &[usize],
) -> Result<Vec<(usize, usize)>, String> {
    let items = comments
        .as_array()
        .ok_or_else(|| format!("'comments' is not an array in --ast-json for '{rel_path}'"))?;
    let mut out = Vec::with_capacity(items.len());
    for item in items {
        let (line, col) = read_line_col(item, rel_path)?;
        let text = item
            .get("text")
            .and_then(Value::as_str)
            .ok_or_else(|| format!("invalid comment.text in --ast-json for '{rel_path}'"))?;
        let start = position_to_byte(source, line_starts, line, col, ColumnUnit::Bytes)
            .ok_or_else(|| {
                format!("invalid comment position {line}:{col} in --ast-json for '{rel_path}'")
            })?;
        let end = start
            .checked_add(text.len())
            .filter(|&e| source.get(start..e) == Some(text))
            .ok_or_else(|| {
                format!("comment span mismatch at {line}:{col} in --ast-json for '{rel_path}'")
            })?;
        out.push((start, end));
    }
    Ok(out)
}

/// Invoke `<compiler> <abs_path> --ast-json --flavor <f>` and extract AST sites and metadata.
///
/// # Errors
/// Returns a message if spawning the compiler fails, the compiler exits non-zero, or its stdout is
/// not valid `--ast-json`.
pub fn parse_file_ast(
    compiler: &Path,
    abs_path: &Path,
    rel_path: &str,
    flavor: &str,
    source: &str,
    line_starts: &[usize],
) -> Result<ParsedAst, String> {
    let output = Command::new(compiler)
        .arg(abs_path)
        .arg("--ast-json")
        .arg("--flavor")
        .arg(flavor)
        .output()
        .map_err(|err| format!("failed to run compiler '{}' on '{rel_path}': {err}", compiler.display()))?;
    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        let first_line = stderr.trim().lines().next().unwrap_or("compiler error");
        return Err(format!("syntax error in '{rel_path}': {first_line}"));
    }
    let root: Value = serde_json::from_slice(&output.stdout)
        .map_err(|err| format!("invalid --ast-json for '{rel_path}': {err}"))?;
    let program = root
        .get("program")
        .ok_or_else(|| format!("missing 'program' in --ast-json for '{rel_path}'"))?;
    let mut binaries = Vec::new();
    walk_binaries(program, rel_path, &mut binaries)?;
    binaries.sort();
    binaries.dedup();
    let comment_ranges = match root.get("comments") {
        Some(c) => collect_comments(c, rel_path, source, line_starts)?,
        None => Vec::new(),
    };
    let enclosing = collect_enclosing(program, rel_path, source, line_starts, &comment_ranges)?;
    Ok(ParsedAst { binaries, enclosing, comment_ranges })
}

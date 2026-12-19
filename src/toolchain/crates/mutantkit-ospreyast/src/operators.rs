//! Stable `core/` operator definitions for the Osprey AST generator (`[OPERATOR-DEFAULT-SET]`).

use std::collections::BTreeSet;

use mutantkit_model::{Operator, OperatorClass};

/// One binary-operator mutation rule shared across every Osprey flavor.
pub struct OperatorSpec {
    /// Stable namespaced operator identifier under `core/`.
    pub id: &'static str,
    /// Shared operator class for filtering and reporting.
    pub category: fn() -> OperatorClass,
    /// Report mutator name matching `packs/dart/operators.toml`.
    pub report_name: &'static str,
    /// Short human summary reported in `DescribeGenerator`.
    pub summary: &'static str,
    /// Whether this operator is active when `operator_ids` is empty.
    pub in_default_set: bool,
    /// Exact operator token to replacement list table.
    pub replacements: &'static [(&'static str, &'static [&'static str])],
}

const ARITH_SWAP: &[(&str, &[&str])] = &[
    ("+", &["-"]),
    ("-", &["+"]),
    ("*", &["/"]),
    ("/", &["*"]),
    ("%", &["*"]),
];

const REL_BOUNDARY: &[(&str, &[&str])] = &[
    ("<", &["<="]),
    ("<=", &["<"]),
    (">", &[">="]),
    (">=", &[">"]),
];

const REL_NEGATE: &[(&str, &[&str])] = &[
    ("==", &["!="]),
    ("!=", &["=="]),
    ("<", &[">="]),
    (">", &["<="]),
    ("<=", &[">"]),
    (">=", &["<"]),
];

const LOGICAL_SWAP: &[(&str, &[&str])] = &[("&&", &["||"]), ("||", &["&&"])];

const ARITH_EXTENDED: &[(&str, &[&str])] = &[
    ("+", &["*"]),
    ("-", &["*"]),
    ("*", &["+"]),
    ("%", &["/"]),
];

const REL_FLIP: &[(&str, &[&str])] = &[
    ("<", &[">"]),
    (">", &["<"]),
    ("<=", &[">="]),
    (">=", &["<="]),
];

fn arithmetic() -> OperatorClass {
    OperatorClass::Arithmetic
}

fn relational() -> OperatorClass {
    OperatorClass::Relational
}

fn logical() -> OperatorClass {
    OperatorClass::Logical
}

/// All binary operators supported by `mutantkit-ospreyast`.
pub const SPECS: &[OperatorSpec] = &[
    OperatorSpec {
        id: "core/arithmetic.swap",
        category: arithmetic,
        report_name: "ArithmeticOperator",
        summary: "Swap arithmetic operator",
        in_default_set: true,
        replacements: ARITH_SWAP,
    },
    OperatorSpec {
        id: "core/relational.boundary",
        category: relational,
        report_name: "EqualityOperator",
        summary: "Shift relational boundary",
        in_default_set: true,
        replacements: REL_BOUNDARY,
    },
    OperatorSpec {
        id: "core/relational.negate",
        category: relational,
        report_name: "EqualityOperator",
        summary: "Negate relational comparison",
        in_default_set: true,
        replacements: REL_NEGATE,
    },
    OperatorSpec {
        id: "core/logical.swap",
        category: logical,
        report_name: "LogicalOperator",
        summary: "Swap logical connective",
        in_default_set: true,
        replacements: LOGICAL_SWAP,
    },
    OperatorSpec {
        id: "core/arithmetic.extended",
        category: arithmetic,
        report_name: "ArithmeticOperator",
        summary: "Additional arithmetic operator replacements",
        in_default_set: false,
        replacements: ARITH_EXTENDED,
    },
    OperatorSpec {
        id: "core/relational.flip",
        category: relational,
        report_name: "EqualityOperator",
        summary: "Reverse relational direction",
        in_default_set: false,
        replacements: REL_FLIP,
    },
];

/// Return model metadata for every operator advertised in `DescribeGenerator`.
#[must_use]
pub fn describe_operators() -> Vec<Operator> {
    SPECS
        .iter()
        .map(|spec| Operator {
            id: spec.id.to_owned(),
            category: (spec.category)(),
            report_name: spec.report_name.to_owned(),
            summary: spec.summary.to_owned(),
            in_default_set: spec.in_default_set,
        })
        .collect()
}

/// Whether `spec` is active for the requested `enabled` operator set.
#[must_use]
pub fn is_enabled(spec: &OperatorSpec, enabled: &BTreeSet<&str>) -> bool {
    if enabled.is_empty() {
        spec.in_default_set
    } else {
        enabled.contains(spec.id)
    }
}

/// Lookup the replacement list for `token` under `spec`.
#[must_use]
pub fn replacements_for(spec: &OperatorSpec, token: &str) -> &'static [&'static str] {
    spec.replacements
        .iter()
        .find(|&&(orig, _)| orig == token)
        .map_or(&[], |&(_, reps)| reps)
}

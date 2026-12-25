"""
Padno Safe Symbolic Math Equivalence Grader (SymPy).
Validates and restricts expression syntax strictly before symbolic parsing to prevent
code injection or exponential resource exhaustion.
"""

from __future__ import annotations

import re
from typing import Any

import sympy as sp
from sympy.parsing.sympy_parser import (
    implicit_multiplication_application,
    parse_expr,
    standard_transformations,
)

TRANSFORMATIONS = standard_transformations + (implicit_multiplication_application,)
MAX_EXPR_LEN = 240
SAFE_CHARS_RE = re.compile(r"^[A-Za-z0-9_+\-*/^().=,\s]+$")
SAFE_SYMPY_GLOBALS: dict[str, Any] = {
    "__builtins__": {},
    "Symbol": sp.Symbol,
    "Integer": sp.Integer,
    "Float": sp.Float,
    "Rational": sp.Rational,
    "Add": sp.Add,
    "Mul": sp.Mul,
    "Pow": sp.Pow,
    "sin": sp.sin,
    "cos": sp.cos,
    "tan": sp.tan,
    "sqrt": sp.sqrt,
    "log": sp.log,
    "exp": sp.exp,
    "Abs": sp.Abs,
    "pi": sp.pi,
    "E": sp.E,
}


def _normalize_math(raw: str) -> str:
    s = raw.strip()[:MAX_EXPR_LEN]
    replacements = {
        "−": "-",
        "–": "-",
        "×": "*",
        "·": "*",
        "÷": "/",
        "ω": "omega",
        "φ": "phi",
        "α": "alpha",
        "β": "beta",
        "θ": "theta",
        "ṁ": "m_dot",
        "Q̇": "Q_dot",
        "\\omega": "omega",
        "\\phi": "phi",
        "\\alpha": "alpha",
        "\\beta": "beta",
        "\\theta": "theta",
        "\\cdot": "*",
        "\\times": "*",
    }
    for k, v in replacements.items():
        s = s.replace(k, v)

    frac_re = re.compile(r"\\frac\{([^{}]+)\}\{([^{}]+)\}")
    for _ in range(8):
        if not frac_re.search(s):
            break
        s = frac_re.sub(r"((\1)/(\2))", s)

    s = re.sub(r"\\dot\{([A-Za-z0-9_]+)\}", r"\1_dot", s)
    s = re.sub(r"_\{([A-Za-z0-9]+)\}", r"_\1", s)
    s = re.sub(r"\[[^\]]*\]", "", s)
    return s.strip()


def _is_safe_expression(expr: str) -> bool:
    if not expr or len(expr) > MAX_EXPR_LEN:
        return False
    if "__" in expr:
        return False
    if not SAFE_CHARS_RE.fullmatch(expr):
        return False
    # Prevent chained or giant exponent CPU/memory exhaustion (e.g. 9**9**9)
    if (expr.count("**") + expr.count("^")) > 2:
        return False
    if re.search(r"(\*\*|\^)\s*[(\s]*\d+\s*(\*\*|\^)", expr):
        return False
    if re.search(r"(\^|\*\*)\s*\d{2,}", expr):
        return False
    return True


def _split_equation(expr_str: str) -> tuple[str | None, str]:
    if "=" in expr_str:
        parts = expr_str.split("=", 1)
        return parts[0].strip(), parts[1].strip()
    return None, expr_str.strip()


def grade_math_equivalence(student_input: str, expected_formula: str) -> dict[str, Any]:
    norm_student = _normalize_math(student_input)
    norm_expected = _normalize_math(expected_formula)

    if not norm_student or not norm_expected:
        return {
            "isEquivalent": False,
            "score": 0.0,
            "reason": "비교할 수식이 비어 있습니다.",
            "normalizedStudent": norm_student,
            "normalizedExpected": norm_expected,
        }

    if not _is_safe_expression(norm_student) or not _is_safe_expression(norm_expected):
        return {
            "isEquivalent": False,
            "score": 0.0,
            "reason": "지원되지 않는 기호가 포함되어 수식을 판별할 수 없습니다.",
            "normalizedStudent": norm_student,
            "normalizedExpected": norm_expected,
        }

    try:
        s_lhs, s_rhs = _split_equation(norm_student)
        e_lhs, e_rhs = _split_equation(norm_expected)

        exp_tokens = set(re.findall(r"[A-Za-z][A-Za-z0-9_]*", norm_expected))
        alias_pairs = [
            ("w", "omega"),
            ("p_g", "p_sat"),
            ("pv", "p_v"),
            ("pa", "p_a"),
            ("pg", "p_g"),
            ("mv", "m_v"),
            ("ma", "m_a"),
            ("ha", "h_a"),
            ("hg", "h_g"),
            ("mdot", "m_dot"),
            ("Qdot", "Q_dot"),
        ]
        for short_sym, canon_sym in alias_pairs:
            if canon_sym in exp_tokens and short_sym not in exp_tokens:
                s_rhs = re.sub(rf"\b{re.escape(short_sym)}\b", canon_sym, s_rhs)
                if s_lhs:
                    s_lhs = re.sub(rf"\b{re.escape(short_sym)}\b", canon_sym, s_lhs)
            elif short_sym in exp_tokens and canon_sym not in exp_tokens:
                s_rhs = re.sub(rf"\b{re.escape(canon_sym)}\b", short_sym, s_rhs)
                if s_lhs:
                    s_lhs = re.sub(rf"\b{re.escape(canon_sym)}\b", short_sym, s_lhs)

        symbol_names = set(
            re.findall(r"[A-Za-z][A-Za-z0-9_]*", f"{s_lhs or ''} {s_rhs} {e_lhs or ''} {e_rhs}")
        )
        local_dict: dict[str, Any] = {
            name: sp.Symbol(name)
            for name in symbol_names
            if name not in SAFE_SYMPY_GLOBALS
        }

        e_expr = parse_expr(
            e_rhs,
            local_dict=local_dict,
            global_dict=SAFE_SYMPY_GLOBALS,
            transformations=TRANSFORMATIONS,
        )
        s_expr = parse_expr(
            s_rhs,
            local_dict=local_dict,
            global_dict=SAFE_SYMPY_GLOBALS,
            transformations=TRANSFORMATIONS,
        )

        diff = sp.simplify(sp.nsimplify(s_expr - e_expr, tolerance=1e-3))
        if diff == 0:
            lhs_ok = True
            if s_lhs and e_lhs:
                sl = parse_expr(
                    s_lhs,
                    local_dict=local_dict,
                    global_dict=SAFE_SYMPY_GLOBALS,
                    transformations=TRANSFORMATIONS,
                )
                el = parse_expr(
                    e_lhs,
                    local_dict=local_dict,
                    global_dict=SAFE_SYMPY_GLOBALS,
                    transformations=TRANSFORMATIONS,
                )
                lhs_ok = sp.simplify(sl - el) == 0
            return {
                "isEquivalent": lhs_ok,
                "score": 1.0 if lhs_ok else 0.85,
                "reason": "수학적으로 정확히 동치인 수식입니다."
                if lhs_ok
                else "우변 식은 동치이나 좌변 기호를 확인해 보세요.",
                "normalizedStudent": norm_student,
                "normalizedExpected": norm_expected,
            }

        free_syms = sorted(list(e_expr.free_symbols | s_expr.free_symbols), key=lambda x: x.name)
        if free_syms:
            subs = {sym: 2.3 + 0.7 * i for i, sym in enumerate(free_syms)}
            val_e = complex(e_expr.evalf(subs=subs))
            val_s = complex(s_expr.evalf(subs=subs))
            rel_err = abs(val_s - val_e) / max(abs(val_e), 1e-6)
            if rel_err < 0.005:
                return {
                    "isEquivalent": True,
                    "score": 0.98,
                    "reason": "수치 근사 동치 검증 통과 (상대 오차 < 0.5%).",
                    "normalizedStudent": norm_student,
                    "normalizedExpected": norm_expected,
                }

        return {
            "isEquivalent": False,
            "score": 0.0,
            "reason": "정답 수식과 일치하지 않습니다.",
            "normalizedStudent": norm_student,
            "normalizedExpected": norm_expected,
        }
    except Exception:
        return {
            "isEquivalent": False,
            "score": 0.0,
            "reason": "수식 형식을 해석할 수 없습니다. 괄호와 연산자를 확인해 주세요.",
            "normalizedStudent": norm_student,
            "normalizedExpected": norm_expected,
        }

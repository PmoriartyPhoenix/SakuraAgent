#!/usr/bin/env python3
"""Deterministic math solver for SakuraAgent's Ensemble feature.

Invoked as a subprocess (never through a shell) with exactly three
arguments: `kind` ("arithmetic" or "equation"), `expression`, and
`variable` (only used for "equation"; pass "" for arithmetic). Never reads
stdin, never writes anything but one JSON line to stdout. This file is
fixed and bundled with the app — the only thing that varies between
invocations is the three argv values, which this script treats as data to
parse, never as code to execute.

Arithmetic is evaluated by walking a restricted `ast` tree directly —
never a raw `eval()` on the input text. Equation solving requires `sympy`
and parses with an explicit empty `global_dict` so no Python builtins are
reachable through the parsed expression.
"""
import ast
import json
import math
import sys

DISALLOWED_SUBSTRINGS = (
    "import", "__", "open(", "exec", "eval", "lambda", ";",
    "os.", "sys.", "subprocess", "getattr", "setattr", "globals", "locals",
)

ALLOWED_CALL_NAMES = {"sqrt", "abs", "pow"}


def emit(result):
    print(json.dumps(result))


def contains_disallowed_token(text):
    lowered = text.lower()
    return any(token in lowered for token in DISALLOWED_SUBSTRINGS)


def eval_arithmetic_node(node):
    if isinstance(node, ast.Expression):
        return eval_arithmetic_node(node.body)
    if isinstance(node, ast.Constant):
        if isinstance(node.value, (int, float)):
            return node.value
        raise ValueError("non-numeric constant")
    if isinstance(node, ast.BinOp):
        left = eval_arithmetic_node(node.left)
        right = eval_arithmetic_node(node.right)
        if isinstance(node.op, ast.Add):
            return left + right
        if isinstance(node.op, ast.Sub):
            return left - right
        if isinstance(node.op, ast.Mult):
            return left * right
        if isinstance(node.op, ast.Div):
            return left / right
        if isinstance(node.op, ast.Pow):
            return left ** right
        if isinstance(node.op, ast.Mod):
            return left % right
        if isinstance(node.op, ast.FloorDiv):
            return left // right
        raise ValueError("disallowed operator")
    if isinstance(node, ast.UnaryOp):
        value = eval_arithmetic_node(node.operand)
        if isinstance(node.op, ast.USub):
            return -value
        if isinstance(node.op, ast.UAdd):
            return value
        raise ValueError("disallowed unary operator")
    if isinstance(node, ast.Call):
        if not isinstance(node.func, ast.Name) or node.func.id not in ALLOWED_CALL_NAMES:
            raise ValueError("disallowed call")
        if node.keywords:
            raise ValueError("disallowed keyword argument")
        args = [eval_arithmetic_node(arg) for arg in node.args]
        if node.func.id == "sqrt" and len(args) == 1:
            return math.sqrt(args[0])
        if node.func.id == "abs" and len(args) == 1:
            return abs(args[0])
        if node.func.id == "pow" and len(args) == 2:
            return args[0] ** args[1]
        raise ValueError("wrong argument count")
    raise ValueError("disallowed expression element")


def solve_arithmetic(expression):
    tree = ast.parse(expression, mode="eval")
    result = eval_arithmetic_node(tree)
    return {"ok": True, "result": format_number(result)}


def format_number(value):
    if isinstance(value, float) and value.is_integer():
        return str(int(value))
    return str(value)


def solve_equation(expression, variable):
    try:
        import sympy
        from sympy.parsing.sympy_parser import parse_expr
    except ImportError:
        return {"ok": False, "error": "sympy not available"}

    if "=" not in expression:
        return {"ok": False, "error": "equation must contain ="}
    if not variable:
        return {"ok": False, "error": "no variable given"}

    left_text, right_text = expression.split("=", 1)
    symbol = sympy.Symbol(variable)
    local_dict = {variable: symbol}
    try:
        left = parse_expr(left_text, local_dict=local_dict, global_dict={})
        right = parse_expr(right_text, local_dict=local_dict, global_dict={})
        solutions = sympy.solve(sympy.Eq(left, right), symbol)
    except Exception as error:
        return {"ok": False, "error": f"could not solve: {error}"}

    if not solutions:
        return {"ok": False, "error": "no solution found"}
    return {"ok": True, "result": ", ".join(str(solution) for solution in solutions)}


def main():
    if len(sys.argv) < 3:
        emit({"ok": False, "error": "usage: math_solver.py <kind> <expression> [variable]"})
        return

    kind = sys.argv[1]
    expression = sys.argv[2]
    variable = sys.argv[3] if len(sys.argv) > 3 else ""

    if contains_disallowed_token(expression) or contains_disallowed_token(variable):
        emit({"ok": False, "error": "disallowed token in input"})
        return

    try:
        if kind == "arithmetic":
            emit(solve_arithmetic(expression))
        elif kind == "equation":
            emit(solve_equation(expression, variable))
        else:
            emit({"ok": False, "error": f"unknown kind: {kind}"})
    except Exception as error:
        emit({"ok": False, "error": f"could not evaluate: {error}"})


if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Deterministic math solver for SakuraAgent's Ensemble feature.

Invoked as a subprocess (never through a shell) with exactly three
arguments: `kind`, `expression`, and `variable`. Never reads stdin, never
writes anything but one JSON line to stdout. This file is fixed and bundled
with the app — the only thing that varies between invocations is the three
argv values, which this script treats as data to parse, never as code to
execute.

Kinds, from arithmetic up through calculus:

  arithmetic  numeric expression: + - * / ** % //, sqrt, abs, pow, sin, cos,
              tan, asin, acos, atan, sind/cosd/tand (degrees), log, ln, log10,
              exp, floor, ceil, factorial, and the constants pi and e.
              Evaluated by walking a restricted `ast` tree — never `eval()`.
              Needs no sympy. Geometry formulas are arithmetic once the
              numbers are filled in, e.g. "pi*3**2".
  equation    one equation in one unknown, e.g. "x**2 - 4 = 0", variable "x".
  system      equations separated by "|", variable "x,y", e.g. "x+y=5 | x-y=1".
  expand      "(x+1)*(y+3)" -> multiplied out (FOIL and beyond).
  factor      "x**2 - 4" -> "(x - 2)*(x + 2)".
  simplify    "sin(x)**2 + cos(x)**2" -> "1".
  derivative  d/dx of the expression; variable "x".
  integral    indefinite (variable "x") or definite (variable "x,0,1").
  limit       variable "x->0" (the point may be oo).
  plot        samples a function for the graph view: expression "x^2 - 4" or
              "y = x^2 - 4", variable "x,-10,10" (variable, from, to). Returns
              a JSON list of [x, y] pairs, y null where undefined. Needs no sympy.

Everything except `arithmetic` requires `sympy`, parsed with an explicit,
fixed namespace and no Python builtins, so nothing but math names is
reachable through the parsed text.
"""
import ast
import json
import math
import re
import sys

DISALLOWED_SUBSTRINGS = (
    "import", "__", "open(", "exec", "eval", "lambda", ";",
    "os.", "sys.", "subprocess", "getattr", "setattr", "globals", "locals",
)

MAX_EXPONENT = 10000
MAX_FACTORIAL = 1000

SYMPY_KINDS = ("equation", "system", "expand", "factor", "simplify", "derivative", "integral", "limit")


def emit(result):
    print(json.dumps(result))


def contains_disallowed_token(text):
    lowered = text.lower()
    return any(token in lowered for token in DISALLOWED_SUBSTRINGS)


# ---------------------------------------------------------------- arithmetic

def safe_pow(base, exponent):
    # A huge integer power would run for minutes; the Swift side times out,
    # but failing fast is kinder.
    if isinstance(exponent, (int, float)) and abs(exponent) > MAX_EXPONENT:
        raise ValueError("exponent too large")
    return base ** exponent


def safe_factorial(value):
    if value > MAX_FACTORIAL:
        raise ValueError("factorial too large")
    return math.factorial(value)


ARITHMETIC_FUNCTIONS = {
    "sqrt": (math.sqrt, (1,)),
    "abs": (abs, (1,)),
    "pow": (safe_pow, (2,)),
    "sin": (math.sin, (1,)),
    "cos": (math.cos, (1,)),
    "tan": (math.tan, (1,)),
    "asin": (math.asin, (1,)),
    "acos": (math.acos, (1,)),
    "atan": (math.atan, (1,)),
    "sind": (lambda d: math.sin(math.radians(d)), (1,)),
    "cosd": (lambda d: math.cos(math.radians(d)), (1,)),
    "tand": (lambda d: math.tan(math.radians(d)), (1,)),
    "log": (math.log, (1, 2)),
    "ln": (math.log, (1,)),
    "log10": (math.log10, (1,)),
    "exp": (math.exp, (1,)),
    "floor": (math.floor, (1,)),
    "ceil": (math.ceil, (1,)),
    "factorial": (safe_factorial, (1,)),
}

ARITHMETIC_CONSTANTS = {"pi": math.pi, "e": math.e}


def eval_arithmetic_node(node, env=None):
    if isinstance(node, ast.Expression):
        return eval_arithmetic_node(node.body, env)
    if isinstance(node, ast.Constant):
        if isinstance(node.value, (int, float)) and not isinstance(node.value, bool):
            return node.value
        raise ValueError("non-numeric constant")
    if isinstance(node, ast.Name):
        if env and node.id in env:
            return env[node.id]
        if node.id in ARITHMETIC_CONSTANTS:
            return ARITHMETIC_CONSTANTS[node.id]
        raise ValueError("unknown name: " + node.id)
    if isinstance(node, ast.BinOp):
        left = eval_arithmetic_node(node.left, env)
        right = eval_arithmetic_node(node.right, env)
        if isinstance(node.op, ast.Add):
            return left + right
        if isinstance(node.op, ast.Sub):
            return left - right
        if isinstance(node.op, ast.Mult):
            return left * right
        if isinstance(node.op, ast.Div):
            return left / right
        if isinstance(node.op, ast.Pow):
            return safe_pow(left, right)
        if isinstance(node.op, ast.Mod):
            return left % right
        if isinstance(node.op, ast.FloorDiv):
            return left // right
        raise ValueError("disallowed operator")
    if isinstance(node, ast.UnaryOp):
        value = eval_arithmetic_node(node.operand, env)
        if isinstance(node.op, ast.USub):
            return -value
        if isinstance(node.op, ast.UAdd):
            return value
        raise ValueError("disallowed unary operator")
    if isinstance(node, ast.Call):
        if not isinstance(node.func, ast.Name) or node.func.id not in ARITHMETIC_FUNCTIONS:
            raise ValueError("disallowed call")
        if node.keywords:
            raise ValueError("disallowed keyword argument")
        function, allowed_counts = ARITHMETIC_FUNCTIONS[node.func.id]
        args = [eval_arithmetic_node(arg, env) for arg in node.args]
        if len(args) not in allowed_counts:
            raise ValueError("wrong argument count")
        return function(*args)
    raise ValueError("disallowed expression element")


def format_number(value):
    if isinstance(value, float):
        # Trim float noise, e.g. sin(pi/6) = 0.49999999999999994 -> 0.5.
        value = round(value, 10)
        if value.is_integer():
            return str(int(value))
    return str(value)


def solve_arithmetic(expression):
    # Students type ^ for powers; in Python that would be XOR.
    tree = ast.parse(expression.strip().replace("^", "**"), mode="eval")
    result = eval_arithmetic_node(tree)
    return {"ok": True, "result": format_number(result)}


# ---------------------------------------------------------------------- plot

PLOT_SAMPLES = 240
PLOT_LIMIT = 1e6


def add_implicit_multiplication(text):
    """2x -> 2*x, 3(x+1) -> 3*(x+1), )( -> )*(, x( -> x*(, 2pi -> 2*pi."""
    text = re.sub(r"(\d|\))\s*(?=[A-Za-z(])", r"\1*", text)
    text = re.sub(r"\)\s*(?=\d)", ")*", text)
    text = re.sub(r"\b([xyt])\s*(?=\()", r"\1*", text)
    return text


def plot_function(expression, variable):
    parts = [part.strip() for part in variable.split(",")] if variable.strip() else ["x"]
    name = parts[0] or "x"
    if not re.fullmatch(r"[A-Za-z]", name):
        return {"ok": False, "error": "plot variable must be one letter"}
    low = float(parts[1]) if len(parts) > 1 else -10.0
    high = float(parts[2]) if len(parts) > 2 else 10.0
    if not low < high:
        return {"ok": False, "error": "plot range needs from < to"}

    text = expression.strip()
    if "=" in text:
        left, right = text.split("=", 1)
        if left.strip().replace(" ", "") not in ("y", "f(%s)" % name):
            return {"ok": False, "error": "plot takes y = ... or just the expression"}
        text = right.strip()
    tree = ast.parse(add_implicit_multiplication(text.replace("^", "**")), mode="eval")

    points = []
    for index in range(PLOT_SAMPLES + 1):
        x = low + (high - low) * index / PLOT_SAMPLES
        try:
            y = eval_arithmetic_node(tree, {name: x})
            if isinstance(y, complex) or math.isnan(y) or math.isinf(y) or abs(y) > PLOT_LIMIT:
                y = None
            else:
                y = round(float(y), 6)
        except (ValueError, ZeroDivisionError, OverflowError):
            y = None
        points.append([round(x, 6), y])
    if all(point[1] is None for point in points):
        return {"ok": False, "error": "the expression has no values in that range"}
    return {"ok": True, "result": json.dumps(points)}


# --------------------------------------------------------------------- sympy

def load_sympy():
    """Returns (sympy, parse_expr, transformations), or None without sympy."""
    try:
        import sympy
        from sympy.parsing.sympy_parser import (
            convert_xor,
            implicit_multiplication_application,
            parse_expr,
            standard_transformations,
        )
    except ImportError:
        return None
    transformations = standard_transformations + (implicit_multiplication_application, convert_xor)
    return sympy, parse_expr, transformations


def build_namespace(sympy):
    """The only names parsed text can reach: no builtins, just math."""
    namespace = {"__builtins__": {}}
    for name in (
        "Integer", "Float", "Rational", "Symbol",
        "sqrt", "sin", "cos", "tan", "cot", "sec", "csc",
        "asin", "acos", "atan", "sinh", "cosh", "tanh",
        "log", "exp", "Abs", "factorial", "binomial", "floor", "ceiling",
        "gcd", "lcm", "Min", "Max", "pi", "E", "oo",
    ):
        namespace[name] = getattr(sympy, name)
    namespace["ln"] = sympy.log
    namespace["abs"] = sympy.Abs
    namespace["arcsin"] = sympy.asin
    namespace["arccos"] = sympy.acos
    namespace["arctan"] = sympy.atan
    return namespace


class SympyContext:
    def __init__(self, loaded):
        self.sympy, self._parse_expr, self._transformations = loaded
        self.namespace = build_namespace(self.sympy)

    def parse(self, text, variable_names=()):
        local = {name: self.sympy.Symbol(name) for name in variable_names}
        return self._parse_expr(
            text.strip(),
            local_dict=local,
            global_dict=self.namespace,
            transformations=self._transformations,
        )

    def symbol(self, name):
        if not re.fullmatch(r"[A-Za-z][A-Za-z0-9_]*", name):
            raise ValueError("bad variable name: " + name)
        return self.sympy.Symbol(name)

    def show(self, value):
        return str(value).replace("**", "^")


def solve_equation(context, expression, variable):
    if "=" not in expression:
        return {"ok": False, "error": "equation must contain ="}
    if any(sign in expression for sign in "<>"):
        return {"ok": False, "error": "inequalities are not supported"}
    if not variable:
        return {"ok": False, "error": "no variable given"}
    sympy = context.sympy
    left_text, right_text = expression.split("=", 1)
    symbol = context.symbol(variable)
    left = context.parse(left_text, [variable])
    right = context.parse(right_text, [variable])
    solutions = sympy.solve(sympy.Eq(left, right), symbol)
    if not solutions:
        return {"ok": False, "error": "no solution found"}
    return {"ok": True, "result": ", ".join(context.show(solution) for solution in solutions)}


def solve_system(context, expression, variable):
    sympy = context.sympy
    names = [name.strip() for name in variable.split(",") if name.strip()]
    if len(names) < 2:
        return {"ok": False, "error": "a system needs at least two variables, like x,y"}
    symbols = [context.symbol(name) for name in names]
    equations = []
    for part in expression.split("|"):
        if "=" not in part:
            return {"ok": False, "error": "each equation must contain ="}
        left_text, right_text = part.split("=", 1)
        equations.append(sympy.Eq(context.parse(left_text, names), context.parse(right_text, names)))
    solutions = sympy.solve(equations, symbols, dict=True)
    if not solutions:
        return {"ok": False, "error": "no solution found"}
    lines = []
    for solution in solutions:
        lines.append(", ".join("%s = %s" % (name, context.show(solution[symbol]))
                               for name, symbol in zip(names, symbols) if symbol in solution))
    return {"ok": True, "result": "; ".join(lines)}


def transform_expression(context, kind, expression):
    if "=" in expression:
        return {"ok": False, "error": "%s takes an expression, not an equation" % kind}
    parsed = context.parse(expression)
    sympy = context.sympy
    if kind == "expand":
        result = sympy.expand(parsed)
    elif kind == "factor":
        result = sympy.factor(parsed)
    else:
        result = sympy.simplify(parsed)
    return {"ok": True, "result": context.show(result)}


def solve_derivative(context, expression, variable):
    name = variable.strip() or "x"
    symbol = context.symbol(name)
    result = context.sympy.diff(context.parse(expression, [name]), symbol)
    return {"ok": True, "result": context.show(result)}


def solve_integral(context, expression, variable):
    sympy = context.sympy
    parts = [part.strip() for part in variable.split(",")] if variable.strip() else ["x"]
    name = parts[0]
    symbol = context.symbol(name)
    parsed = context.parse(expression, [name])
    if len(parts) == 3:
        lower = context.parse(parts[1], [name])
        upper = context.parse(parts[2], [name])
        return {"ok": True, "result": context.show(sympy.integrate(parsed, (symbol, lower, upper)))}
    if len(parts) != 1:
        return {"ok": False, "error": "integral variable is x or x,lower,upper"}
    return {"ok": True, "result": context.show(sympy.integrate(parsed, symbol)) + " + C"}


def solve_limit(context, expression, variable):
    match = re.fullmatch(r"\s*([A-Za-z][A-Za-z0-9_]*)\s*->\s*(.+?)\s*", variable)
    if not match:
        return {"ok": False, "error": "limit variable looks like x->0"}
    name, point_text = match.groups()
    symbol = context.symbol(name)
    point = context.parse(point_text, [name])
    result = context.sympy.limit(context.parse(expression, [name]), symbol, point)
    return {"ok": True, "result": context.show(result)}


def solve_with_sympy(kind, expression, variable):
    loaded = load_sympy()
    if loaded is None:
        return {"ok": False, "error": "sympy not available"}
    context = SympyContext(loaded)
    try:
        if kind == "equation":
            return solve_equation(context, expression, variable)
        if kind == "system":
            return solve_system(context, expression, variable)
        if kind in ("expand", "factor", "simplify"):
            return transform_expression(context, kind, expression)
        if kind == "derivative":
            return solve_derivative(context, expression, variable)
        if kind == "integral":
            return solve_integral(context, expression, variable)
        if kind == "limit":
            return solve_limit(context, expression, variable)
    except Exception as error:
        return {"ok": False, "error": "could not solve: %s" % error}
    return {"ok": False, "error": "unknown kind: %s" % kind}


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
        elif kind == "plot":
            emit(plot_function(expression, variable))
        elif kind in SYMPY_KINDS:
            emit(solve_with_sympy(kind, expression, variable))
        else:
            emit({"ok": False, "error": "unknown kind: %s" % kind})
    except Exception as error:
        emit({"ok": False, "error": "could not evaluate: %s" % error})


if __name__ == "__main__":
    main()

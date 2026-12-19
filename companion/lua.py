from __future__ import annotations

from dataclasses import dataclass
from typing import Any

GLOBAL_NAME = "HuckDB"
MAX_DEPTH = 64

LuaValue = Any


class LuaParseError(ValueError):
    pass


@dataclass
class _Cursor:
    src: str
    i: int = 0

    def eof(self) -> bool:
        return self.i >= len(self.src)

    def peek(self) -> str:
        if self.eof():
            return ""
        return self.src[self.i]

    def startswith(self, s: str) -> bool:
        return self.src.startswith(s, self.i)

    def where(self) -> str:
        line = self.src.count("\n", 0, self.i) + 1
        col = self.i - self.src.rfind("\n", 0, self.i)
        return f"line {line} col {col}"


def parse_savedvariables(text: str, global_name: str = GLOBAL_NAME) -> dict[str, Any]:
    if text.startswith("\ufeff"):
        text = text[1:]
    c = _Cursor(text)
    _skip(c)
    name = _ident(c)
    if name != global_name:
        raise LuaParseError(f"{c.where()}: expected {global_name}, got {name!r}")
    _skip(c)
    _eat(c, "=")
    _skip(c)
    value = _value(c, 0)
    _skip(c)
    if not c.eof():
        raise LuaParseError(f"{c.where()}: trailing content after {global_name}")
    if not isinstance(value, dict):
        raise LuaParseError(f"{global_name} must be a table")
    return value


def parse_module_table(text: str) -> tuple[str | None, dict[Any, Any]]:
    """Parse an ItemTree or ItemTree_Data generated Lua module without executing Lua.

    Supports the three safe wrapper shapes documented in docs/itemtree-architecture.md:
    - ``Data.modules["<Name>"] = function() return { ... } end`` -> ``(name, table)``
    - ``Data.Meta = { ... }`` -> ``(None, table)``
    - ``Data.modules["<Name>"] = function(step) local m = { ... } ... return m end``
      -> ``(name, table)``

    Unexpected executable statements raise ``LuaParseError``.
    """
    if text.startswith("\ufeff"):
        text = text[1:]
    c = _Cursor(text)
    _skip(c)
    _skip_module_preamble(c)
    _skip(c)
    _eat_word(c, "Data")
    _skip(c)
    _eat(c, ".")
    _skip(c)
    target = _ident(c)
    if target == "Meta":
        _skip(c)
        _eat(c, "=")
        _skip(c)
        value = _table(c, 0)
        _skip(c)
        if not c.eof():
            raise LuaParseError(f"{c.where()}: trailing content after Data.Meta")
        return None, value
    if target != "modules":
        raise LuaParseError(f"{c.where()}: expected Data.modules or Data.Meta, got Data.{target}")
    _skip(c)
    _eat(c, "[")
    _skip(c)
    if not (c.startswith('"') or c.startswith("'")):
        raise LuaParseError(f"{c.where()}: expected string module name")
    module_name = _string(c)
    _skip(c)
    _eat(c, "]")
    _skip(c)
    _eat(c, "=")
    _skip(c)
    _eat_word(c, "function")
    _skip(c)
    _eat(c, "(")
    _skip(c)
    step_param: str | None = None
    if c.peek() != ")":
        step_param = _ident(c)
        _skip(c)
    _eat(c, ")")
    _skip(c)
    if _peek_word(c, "return"):
        if step_param is not None:
            raise LuaParseError(f"{c.where()}: unexpected parameter {step_param!r} on direct return module")
        _eat_word(c, "return")
        _skip(c)
        value = _table(c, 0)
        _skip(c)
        _eat_word(c, "end")
    elif _peek_word(c, "local"):
        value = _parse_chunked_builder(c, step_param)
    else:
        raise LuaParseError(f"{c.where()}: unexpected statement inside module function")
    _skip(c)
    if not c.eof():
        raise LuaParseError(f"{c.where()}: trailing content after module definition")
    return module_name, value


def _peek_word(c: _Cursor, word: str) -> bool:
    return c.startswith(word) and _keyword_end(c, len(word))


def _eat_word(c: _Cursor, word: str) -> None:
    if not _peek_word(c, word):
        raise LuaParseError(f"{c.where()}: expected {word!r}")
    c.i += len(word)


def _skip_module_preamble(c: _Cursor) -> None:
    while not c.eof():
        _skip(c)
        if _peek_word(c, "local"):
            saved = c.i
            _eat_word(c, "local")
            _skip(c)
            first = _ident(c)
            _skip(c)
            if first == "_" and c.peek() == ",":
                c.i += 1
                _skip(c)
                _eat_word(c, "ItemTree")
                _skip(c)
                _eat(c, "=")
                _skip(c)
                _eat(c, "...")
                continue
            if first == "Data" and c.peek() == "=":
                c.i += 1
                _skip(c)
                _eat_word(c, "ItemTree")
                _skip(c)
                _eat(c, ".")
                _skip(c)
                _eat_word(c, "Data")
                _skip(c)
                _eat_word(c, "or")
                _skip(c)
                _eat(c, "{")
                _skip(c)
                _eat(c, "}")
                continue
            c.i = saved
            raise LuaParseError(f"{c.where()}: unexpected local declaration in module preamble")
        if _peek_word(c, "if"):
            _eat_word(c, "if")
            _skip(c)
            _eat_word(c, "type")
            _skip(c)
            _eat(c, "(")
            _skip(c)
            _eat_word(c, "ItemTree")
            _skip(c)
            _eat(c, ")")
            _skip(c)
            _eat(c, "~=")
            _skip(c)
            if _string(c) != "table":
                raise LuaParseError(f"{c.where()}: unexpected type check in module preamble")
            _skip(c)
            _eat_word(c, "or")
            _skip(c)
            _eat_word(c, "type")
            _skip(c)
            _eat(c, "(")
            _skip(c)
            _eat_word(c, "ItemTree")
            _skip(c)
            _eat(c, ".")
            _skip(c)
            _eat_word(c, "Data")
            _skip(c)
            _eat(c, ")")
            _skip(c)
            _eat(c, "~=")
            _skip(c)
            if _string(c) != "table":
                raise LuaParseError(f"{c.where()}: unexpected type check in module preamble")
            _skip(c)
            _eat_word(c, "then")
            _skip(c)
            _eat_word(c, "ItemTree")
            _skip(c)
            _eat(c, "=")
            _skip(c)
            _eat_word(c, "rawget")
            _skip(c)
            _eat(c, "(")
            _skip(c)
            _eat_word(c, "_G")
            _skip(c)
            _eat(c, ",")
            _skip(c)
            if _string(c) != "ItemTree":
                raise LuaParseError(f"{c.where()}: unexpected rawget key in module preamble")
            _skip(c)
            _eat(c, ")")
            _skip(c)
            _eat_word(c, "or")
            _skip(c)
            _eat_word(c, "ItemTree")
            _skip(c)
            _eat_word(c, "end")
            continue
        if _peek_word(c, "ItemTree"):
            _eat_word(c, "ItemTree")
            _skip(c)
            _eat(c, ".")
            _skip(c)
            _eat_word(c, "Data")
            _skip(c)
            _eat(c, "=")
            _skip(c)
            _eat_word(c, "Data")
            continue
        if _peek_word(c, "Data"):
            saved = c.i
            _eat_word(c, "Data")
            _skip(c)
            _eat(c, ".")
            _skip(c)
            field = _ident(c)
            _skip(c)
            if field == "modules" and c.peek() == "=":
                c.i += 1
                _skip(c)
                _eat_word(c, "Data")
                _skip(c)
                _eat(c, ".")
                _skip(c)
                _eat_word(c, "modules")
                _skip(c)
                _eat_word(c, "or")
                _skip(c)
                _eat(c, "{")
                _skip(c)
                _eat(c, "}")
                continue
            c.i = saved
            return
        raise LuaParseError(f"{c.where()}: unexpected statement in module preamble")


def _parse_chunked_builder(c: _Cursor, step_param: str | None) -> dict[Any, Any]:
    _eat_word(c, "local")
    _skip(c)
    var = _ident(c)
    _skip(c)
    _eat(c, "=")
    _skip(c)
    table = _table(c, 0)
    while True:
        _skip(c)
        if _peek_word(c, "if"):
            if step_param is None:
                raise LuaParseError(f"{c.where()}: unexpected if-statement without step parameter")
            _eat_word(c, "if")
            _skip(c)
            _eat_word(c, step_param)
            _skip(c)
            _eat_word(c, "then")
            _skip(c)
            _eat_word(c, step_param)
            _skip(c)
            _eat(c, "(")
            _skip(c)
            _eat(c, ")")
            _skip(c)
            _eat_word(c, "end")
            continue
        if _peek_word(c, "for"):
            _eat_word(c, "for")
            _skip(c)
            key_var = _ident(c)
            _skip(c)
            _eat(c, ",")
            _skip(c)
            val_var = _ident(c)
            _skip(c)
            _eat_word(c, "in")
            _skip(c)
            _eat_word(c, "pairs")
            _skip(c)
            _eat(c, "(")
            _skip(c)
            chunk = _table(c, 0)
            _skip(c)
            _eat(c, ")")
            _skip(c)
            _eat_word(c, "do")
            _skip(c)
            _eat_word(c, var)
            _skip(c)
            _eat(c, ".")
            _skip(c)
            field = _ident(c)
            _skip(c)
            _eat(c, "[")
            _skip(c)
            _eat_word(c, key_var)
            _skip(c)
            _eat(c, "]")
            _skip(c)
            _eat(c, "=")
            _skip(c)
            _eat_word(c, val_var)
            _skip(c)
            _eat_word(c, "end")
            dest = table.get(field)
            if not isinstance(dest, dict):
                raise LuaParseError(f"{c.where()}: field {field!r} must be initialised to a table before merging")
            dest.update(chunk)
            continue
        if _peek_word(c, "return"):
            _eat_word(c, "return")
            _skip(c)
            _eat_word(c, var)
            _skip(c)
            _eat_word(c, "end")
            return table
        if _peek_word(c, var):
            _eat_word(c, var)
            _skip(c)
            _eat(c, ".")
            _skip(c)
            field = _ident(c)
            _skip(c)
            _eat(c, "=")
            _skip(c)
            table[field] = _table(c, 0)
            continue
        raise LuaParseError(f"{c.where()}: unexpected statement in chunked module builder")


def lua_to_jsonable(value: LuaValue) -> Any:
    if value is None or isinstance(value, (bool, int, float, str)):
        return value
    if not isinstance(value, dict):
        raise LuaParseError(f"unsupported Lua value {type(value).__name__}")
    if _is_array(value):
        return [lua_to_jsonable(value[i]) for i in sorted(value)]
    out: dict[str, Any] = {}
    for key, item in value.items():
        if item is None:
            continue
        out[str(key)] = lua_to_jsonable(item)
    return out


def _is_array(table: dict[Any, Any]) -> bool:
    if not table:
        return False
    return all(type(k) is int and k >= 1 for k in table)


def _skip(c: _Cursor) -> None:
    while not c.eof():
        ch = c.peek()
        if ch in " \t\r\n":
            c.i += 1
            continue
        if c.startswith("--"):
            c.i += 2
            if c.startswith("[["):
                c.i += 2
                end = c.src.find("]]", c.i)
                if end < 0:
                    raise LuaParseError(f"{c.where()}: unterminated long comment")
                c.i = end + 2
            else:
                while not c.eof() and c.peek() not in "\r\n":
                    c.i += 1
            continue
        return


def _eat(c: _Cursor, s: str) -> None:
    if not c.startswith(s):
        raise LuaParseError(f"{c.where()}: expected {s!r}")
    c.i += len(s)


def _ident(c: _Cursor) -> str:
    if c.eof() or not (c.peek().isalpha() or c.peek() == "_"):
        raise LuaParseError(f"{c.where()}: expected identifier")
    start = c.i
    c.i += 1
    while not c.eof() and (c.peek().isalnum() or c.peek() == "_"):
        c.i += 1
    return c.src[start : c.i]


def _value(c: _Cursor, depth: int = 0) -> LuaValue:
    if depth > MAX_DEPTH:
        raise LuaParseError(f"{c.where()}: table nesting too deep")
    _skip(c)
    if c.startswith("{"):
        return _table(c, depth)
    if c.startswith('"') or c.startswith("'"):
        return _string(c)
    if c.startswith("true") and _keyword_end(c, 4):
        c.i += 4
        return True
    if c.startswith("false") and _keyword_end(c, 5):
        c.i += 5
        return False
    if c.startswith("nil") and _keyword_end(c, 3):
        c.i += 3
        return None
    return _number(c)


def _keyword_end(c: _Cursor, n: int) -> bool:
    nxt = c.src[c.i + n : c.i + n + 1]
    return nxt == "" or not (nxt.isalnum() or nxt == "_")


def _number(c: _Cursor) -> int | float:
    start = c.i
    if c.peek() == "-":
        c.i += 1
    if c.peek() == ".":
        c.i += 1
        if c.eof() or not c.peek().isdigit():
            raise LuaParseError(f"{c.where()}: bad number")
        while not c.eof() and c.peek().isdigit():
            c.i += 1
    elif not c.eof() and c.peek().isdigit():
        while not c.eof() and c.peek().isdigit():
            c.i += 1
        if c.peek() == ".":
            c.i += 1
            while not c.eof() and c.peek().isdigit():
                c.i += 1
    else:
        raise LuaParseError(f"{c.where()}: expected value")
    if c.peek() in "eE":
        c.i += 1
        if c.peek() in "+-":
            c.i += 1
        if c.eof() or not c.peek().isdigit():
            raise LuaParseError(f"{c.where()}: bad exponent")
        while not c.eof() and c.peek().isdigit():
            c.i += 1
    raw = c.src[start : c.i]
    if any(ch in raw for ch in ".eE"):
        return float(raw)
    return int(raw)


def _string(c: _Cursor) -> str:
    quote = c.peek()
    c.i += 1
    out: list[str] = []
    while not c.eof():
        ch = c.peek()
        if ch == quote:
            c.i += 1
            return "".join(out)
        if ch == "\\":
            c.i += 1
            out.append(_escape(c))
            continue
        if ch == "\n":
            raise LuaParseError(f"{c.where()}: unterminated string")
        out.append(ch)
        c.i += 1
    raise LuaParseError(f"{c.where()}: unterminated string")


def _escape(c: _Cursor) -> str:
    if c.eof():
        raise LuaParseError(f"{c.where()}: unterminated escape")
    ch = c.peek()
    c.i += 1
    mapping = {
        "n": "\n",
        "t": "\t",
        "r": "\r",
        "a": "\a",
        "b": "\b",
        "f": "\f",
        "v": "\v",
        "\\": "\\",
        '"': '"',
        "'": "'",
    }
    if ch in mapping:
        return mapping[ch]
    if ch.isdigit():
        digits = ch
        while len(digits) < 3 and not c.eof() and c.peek().isdigit():
            digits += c.peek()
            c.i += 1
        return chr(int(digits, 10) % 256)
    if ch == "x":
        hexpart = c.src[c.i : c.i + 2]
        if len(hexpart) < 2 or any(x not in "0123456789abcdefABCDEF" for x in hexpart):
            raise LuaParseError(f"{c.where()}: bad hex escape")
        c.i += 2
        return chr(int(hexpart, 16))
    return ch


def _table(c: _Cursor, depth: int) -> dict[Any, Any]:
    _eat(c, "{")
    table: dict[Any, Any] = {}
    array_i = 1
    _skip(c)
    while not c.eof() and c.peek() != "}":
        _skip(c)
        if c.peek() == "}":
            break
        if c.peek() == "[":
            c.i += 1
            _skip(c)
            key = _value(c, depth + 1)
            _skip(c)
            _eat(c, "]")
            _skip(c)
            _eat(c, "=")
            _skip(c)
            table[key] = _value(c, depth + 1)
        elif c.peek().isalpha() or c.peek() == "_":
            saved = c.i
            ident = _ident(c)
            _skip(c)
            if c.peek() == "=":
                c.i += 1
                _skip(c)
                table[ident] = _value(c, depth + 1)
            else:
                c.i = saved
                table[array_i] = _value(c, depth + 1)
                array_i += 1
        else:
            table[array_i] = _value(c, depth + 1)
            array_i += 1
        _skip(c)
        if c.peek() in ",;":
            c.i += 1
            _skip(c)
    _eat(c, "}")
    return table

#!/usr/bin/env python3
"""Uso: python build.py <source do Infinite Yield 6.5> <saida.lua>"""
import re, sys
from pathlib import Path

def once(s, old, new):
    n = s.count(old)
    if n != 1:
        sys.exit(f"ancora encontrada {n} vez(es), esperado 1: {old[:70]!r}")
    return s.replace(old, new)

def build(src, ui):
    # tecla de prefixo
    src = once(src,
        "\tif (Key==prefix) then\n",
        "\tif (Key==prefix) then\n\t\tif NexusUI and NexusUI.OnPrefixKey then NexusUI.OnPrefixKey() return end\n")
    # botao mobile classico precisa ser alcancavel pela camada nova
    src = once(src,
        "\tQuickCapture.Parent = PARENT\n",
        "\tQuickCapture.Parent = PARENT\n\tNexusLegacyQuickCapture = QuickCapture\n")
    # a intro classica (ultimo task.spawn) vira fallback
    marker = "task.spawn(function()\n    task.wait()\n    pcall(function()\n        Credits:TweenPosition("
    if src.count(marker) != 1:
        sys.exit("ancora da intro classica nao encontrada")
    head, tail = src.split(marker)
    intro = (marker + tail).rstrip()
    if not intro.endswith("minimizeHolder()\nend)"):
        sys.exit("fim do script diferente do esperado")
    intro = intro.replace("task.spawn(function()", "function NexusUI.RunLegacyIntro()\n  task.spawn(function()", 1) + "\nend"
    return head + ui.rstrip() + "\n\n" + intro + "\n\nNexusUI.Boot()\n"

if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    raw = Path(sys.argv[1]).read_bytes().decode("utf-8")
    out = build(raw.replace("\r\n", "\n"), (Path(__file__).parent / "nexus_ui.lua").read_text("utf-8"))
    Path(sys.argv[2]).write_bytes(out.encode("utf-8"))
    print("ok:", sys.argv[2], out.count("\n"), "linhas")

"""Compiles the design with Verilator and runs one set of cocotb tests on it."""
import importlib.util
import os
import sys
from pathlib import Path

from cocotb_tools.check_results import get_results
from cocotb_tools.runner import get_runner

ROOT = Path(__file__).resolve().parent.parent
FILES = {
    "counter": ["counter"],
    "parser": ["itch_pkg", "itch_parser"],
    "find": ["find_best"],
    "book": ["itch_pkg", "itch_parser", "ram", "find_best", "order_book", "itch_top"],
}
TOP = {"counter": "counter", "parser": "itch_parser", "find": "find_best",
       "book": "itch_top"}

# Prefer the Verilator installed by requirements.txt: Linux packages are often
# too old for cocotb 2.
found = importlib.util.find_spec("verilator")
if found and found.origin:
    bin_dir = Path(found.origin).parent / "bin"
    os.environ["PATH"] = f"{bin_dir}{os.pathsep}{os.environ['PATH']}"

part, src = sys.argv[1], sys.argv[2]


def pick(name):
    """Use learn/<name>.sv if it exists, otherwise the finished rtl/ version."""
    mine = ROOT / src / f"{name}.sv"
    return mine if mine.exists() else ROOT / "rtl" / f"{name}.sv"


waves = bool(os.getenv("WAVES"))
runner = get_runner("verilator")
build = ROOT / "build" / f"{src}_{part}{'_waves' if waves else ''}"
runner.build(sources=[pick(f) for f in FILES[part]], hdl_toplevel=TOP[part],
             build_dir=build, build_args=["-Wall", "-Wno-fatal"], waves=waves, always=True)
results = runner.test(hdl_toplevel=TOP[part], test_module=f"test_{part}", waves=waves,
                      test_dir=ROOT / "tests", build_dir=build,
                      results_xml=str(build / "results.xml"))
total, failed = get_results(results)
print(f"\n{part} ({src}): {total - failed} of {total} tests passed")
if waves:
    print("Waveform files:", *[p for d in (build, ROOT / "tests") for p in d.glob("dump.*")])
sys.exit(failed != 0 or total == 0)

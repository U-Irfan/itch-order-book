import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge


@cocotb.test()
async def finds_highest_bit(dut):
    """HIGHEST defaults to 1. The lowest-bit version is tested by `make book`."""
    Clock(dut.clk, 10, unit="ns").start()
    rng = random.Random(5)
    maps = [1 << i for i in range(256)] + [(1 << 256) - 1]
    maps += [rng.getrandbits(256) >> rng.randrange(255) | 1 for _ in range(500)]
    await FallingEdge(dut.clk)
    for value in maps:
        dut.map.value = value
        await FallingEdge(dut.clk)
        want = value.bit_length() - 1
        assert int(dut.index.value) == want, f"map {value:#x}: want {want}"

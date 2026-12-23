import random

import cocotb
import itch_model as m
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge

ADD, REDUCE, DELETE, REPLACE = 1, 2, 3, 4


async def start(dut):
    Clock(dut.clk, 10, unit="ns").start()
    dut.rst.value, dut.in_valid.value, dut.in_data.value = 1, 0, 0
    for _ in range(3):
        await FallingEdge(dut.clk)
    dut.rst.value = 0


async def send(dut, data, gap=0.0, rng=random.Random(1)):
    """Send bytes; return [(byte index, fields)] for each op, and error count."""
    ops, errors = [], 0

    def look(i):
        nonlocal errors
        errors += int(dut.err_length.value)
        if dut.op_valid.value == 1:
            names = ("op", "locate", "ref_num", "new_ref", "is_buy", "shares", "price")
            ops.append((i, {n: int(getattr(dut, n).value) for n in names}))

    for i, byte in enumerate(data):
        while rng.random() < gap:
            dut.in_valid.value = 0
            dut.in_data.value = rng.getrandbits(8)
            await FallingEdge(dut.clk)
            look(None)
        dut.in_valid.value, dut.in_data.value = 1, byte
        await FallingEdge(dut.clk)
        look(i)
    dut.in_valid.value = 0
    await FallingEdge(dut.clk)
    look(None)
    return ops, errors


def check(got, **want):
    for name, value in want.items():
        assert got[name] == value, f"{name}: got {got[name]:#x}, want {value:#x}"


@cocotb.test()
async def decodes_each_type(dut):
    await start(dut)
    big = 0x0123456789ABCDEF
    cases = [
        (m.add(big, "B", 300, 1_012_500, locate=0x1234),
         dict(op=ADD, ref_num=big, is_buy=1, shares=300, price=1_012_500, locate=0x1234)),
        (m.add(5, "S", 0xDEADBEEF, 0x01020304, mpid=True),
         dict(op=ADD, ref_num=5, is_buy=0, shares=0xDEADBEEF, price=0x01020304)),
        (m.execute(big, 50), dict(op=REDUCE, ref_num=big, shares=50)),
        (m.execute_price(9, 51, 77), dict(op=REDUCE, ref_num=9, shares=51)),
        (m.cancel(10, 52), dict(op=REDUCE, ref_num=10, shares=52)),
        (m.delete(big), dict(op=DELETE, ref_num=big, locate=1)),
        (m.replace(11, big, 53, 999), dict(op=REPLACE, ref_num=11, new_ref=big,
                                           shares=53, price=999)),
    ]
    for data, want in cases:
        ops, errors = await send(dut, data)
        assert len(ops) == 1 and errors == 0, f"expected one op, got {ops}"
        when, got = ops[0]
        assert when == len(data) - 1, "op_valid must come right after the last byte"
        check(got, **want)


@cocotb.test()
async def skips_unknown_and_bad_messages(dut):
    await start(dut)
    unknown = m.frame(b"S" + bytes(11))
    bad = m.frame(b"D" + bytes(20))           # a D must be 19 bytes, this is 21
    empty = m.frame(b"")
    ops, errors = await send(dut, unknown + bad + empty + m.delete(42))
    assert errors == 1
    assert len(ops) == 1, "must recover and decode the next good message"
    check(ops[0][1], op=DELETE, ref_num=42)


@cocotb.test()
async def survives_gaps_between_bytes(dut):
    await start(dut)
    rng = random.Random(3)
    refs = [rng.getrandbits(64) for _ in range(200)]
    data = b"".join(m.add(r, "B", r & 0xFFFF, r & 0xFFFFFFFF) for r in refs)
    ops, errors = await send(dut, data, gap=0.4)
    assert errors == 0 and len(ops) == len(refs)
    for r, (_, got) in zip(refs, ops):
        check(got, ref_num=r, shares=r & 0xFFFF, price=r & 0xFFFFFFFF)

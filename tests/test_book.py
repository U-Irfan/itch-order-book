"""Tests the whole design: bytes in, best bid and ask out."""
import os
from collections import Counter

import cocotb
import itch_model as m
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge

ERRORS = ("err_length", "err_miss", "err_collision", "err_overrun")
P = m.BASE


class Bench:
    def __init__(self, dut):
        self.dut, self.cycle, self.results, self.errors = dut, 0, [], Counter()

    async def start(self):
        d = self.dut
        Clock(d.clk, 10, unit="ns").start()
        d.rst.value, d.in_valid.value, d.in_data.value = 1, 0, 0
        for _ in range(3):
            await FallingEdge(d.clk)
        d.rst.value = 0
        await FallingEdge(d.clk)
        await self.wait_ready()
        return self

    async def wait_ready(self):
        for _ in range(3 * m.SLOTS):
            if self.dut.ready.value == 1:
                return
            await FallingEdge(self.dut.clk)
        raise AssertionError("ready never went to 1 after reset")

    async def tick(self):
        d = self.dut
        await FallingEdge(d.clk)
        self.cycle += 1
        for e in ERRORS:
            self.errors[e] += int(getattr(d, e).value)
        if d.bbo_valid.value == 1:
            self.results.append((self.cycle, tuple(int(x.value) for x in (
                d.bid_price, d.bid_shares, d.ask_price, d.ask_shares))))

    async def send(self, data):
        """Send with no gaps. Returns the cycle on which the last byte went in."""
        for byte in data:
            self.dut.in_valid.value, self.dut.in_data.value = 1, byte
            await self.tick()
        self.dut.in_valid.value = 0
        return self.cycle

    async def ask(self, data):
        """Send one message, wait, return the resulting best prices."""
        self.results.clear()
        await self.send(data)
        for _ in range(20):
            await self.tick()
        return self.results[-1][1] if self.results else None


@cocotb.test()
async def worked_example(dut):
    b = await Bench(dut).start()
    assert await b.ask(m.add(1, "B", 100, P + 1000)) == (P + 1000, 100, 0, 0)
    assert await b.ask(m.add(2, "B", 200, P + 1200)) == (P + 1200, 200, 0, 0)
    assert await b.ask(m.add(3, "S", 300, P + 1500)) == (P + 1200, 200, P + 1500, 300)
    assert await b.ask(m.add(4, "B", 50, P + 1200)) == (P + 1200, 250, P + 1500, 300)
    assert await b.ask(m.execute(2, 150)) == (P + 1200, 100, P + 1500, 300)
    assert await b.ask(m.replace(3, 5, 80, P + 1300)) == (P + 1200, 100, P + 1300, 80)
    assert await b.ask(m.delete(2)) == (P + 1200, 50, P + 1300, 80)
    assert await b.ask(m.cancel(4, 50)) == (P + 1000, 100, P + 1300, 80)
    assert sum(b.errors.values()) == 0


@cocotb.test()
async def every_level_converts_exactly(dut):
    b = await Bench(dut).start()
    for level in range(m.LEVELS):
        price = P + level * m.TICK
        assert await b.ask(m.add(level + 1, "B", 10, price)) == (price, 10, 0, 0)
        assert await b.ask(m.delete(level + 1)) == (0, 0, 0, 0)


@cocotb.test()
async def reports_errors(dut):
    b = await Bench(dut).start()
    await b.ask(m.add(7, "B", 100, P))
    # Same slot (low 12 bits), different id: the newcomer is dropped.
    assert await b.ask(m.add(7 + m.SLOTS, "B", 999, P + 500)) == (P, 100, 0, 0)
    assert b.errors["err_collision"] == 1
    # Deleting the dropped order must not remove order 7.
    assert await b.ask(m.delete(7 + m.SLOTS)) == (P, 100, 0, 0)
    assert b.errors["err_miss"] == 1
    assert await b.ask(m.replace(12345, 12346, 5, P)) == (P, 100, 0, 0)
    assert b.errors["err_miss"] == 2


@cocotb.test()
async def finished_orders_leave_nothing_behind(dut):
    b = await Bench(dut).start()
    # Cancelling more shares than the order has must stop at zero.
    await b.ask(m.add(20, "B", 100, P + 300))
    await b.ask(m.add(21, "B", 40, P + 300))
    assert await b.ask(m.cancel(21, 41)) == (P + 300, 100, 0, 0)
    # A fully executed order frees its slot for a new id.
    assert await b.ask(m.execute(20, 100)) == (0, 0, 0, 0)
    assert await b.ask(m.add(20 + m.SLOTS, "S", 9, P)) == (0, 0, P, 9)
    assert sum(b.errors.values()) == 0


@cocotb.test()
async def random_messages_match_software_book(dut):
    """Back-to-back random messages at full rate, checked after every message."""
    seeds, count = int(os.getenv("SEEDS", "4")), int(os.getenv("COUNT", "5000"))
    b = await Bench(dut).start()
    latency, checked = {}, 0
    for seed in range(seeds):
        # Clear the book between seeds.
        dut.rst.value = 1
        await b.tick()
        dut.rst.value = 0
        await b.tick()
        await b.wait_ready()
        b.results.clear()
        want = []
        for msg, best in m.random_session(seed, count):
            sent = await b.send(msg)
            if best is not None:
                want.append((sent, chr(msg[2]), best))
        for _ in range(20):
            await b.tick()
        assert len(b.results) == len(want), "one result per message expected"
        for i, ((sent, kind, best), (when, got)) in enumerate(zip(want, b.results)):
            assert got == best, f"seed {seed} msg {i} ({kind}): got {got}, want {best}"
            latency.setdefault(kind, Counter())[when - sent] += 1
            checked += 1
    assert sum(b.errors.values()) == 0, b.errors
    dut._log.info("%d results matched the software book", checked)
    for kind in sorted(latency):
        dut._log.info("latency %s: %s", kind, dict(sorted(latency[kind].items())))

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import FallingEdge


@cocotb.test()
async def counts_holds_and_resets(dut):
    Clock(dut.clk, 10, unit="ns").start()
    dut.rst.value, dut.enable.value = 1, 0
    await FallingEdge(dut.clk)
    await FallingEdge(dut.clk)
    assert dut.count.value == 0, "reset should set count to 0"
    dut.rst.value, dut.enable.value = 0, 1
    for want in range(1, 300):
        await FallingEdge(dut.clk)
        assert dut.count.value == want % 256, "should add 1 per clock and wrap at 256"
    dut.enable.value = 0
    held = int(dut.count.value)
    await FallingEdge(dut.clk)
    assert dut.count.value == held, "should hold while enable is 0"
    dut.rst.value = 1
    await FallingEdge(dut.clk)
    assert dut.count.value == 0

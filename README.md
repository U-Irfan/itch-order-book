# ITCH order book in SystemVerilog

Reads a NASDAQ ITCH 5.0 style byte stream, one byte per clock, and keeps the
best bid and best ask for one stock in hardware.

`rtl/` is the finished design. `learn/` holds practice files: the same modules
with the logic taken out, checked by the same tests.

## Run it (Ubuntu)

    sudo apt install -y build-essential perl python3-venv
    python3 -m venv .venv
    . .venv/bin/activate
    pip install -r requirements.txt
    make test                # the reference design
    make counter SRC=learn   # a practice file

`make synth` reports size and clock speed. First run
`pip install -r synth/requirements.txt`. The first run can take 10 minutes or
more while the tools set themselves up. Later runs are much quicker.

`make waves` writes a waveform file. Open it with GTKWave or Surfer.

## Results for the reference design

| Measure | Result |
|---|---|
| Add, execute, cancel, delete | 12 clocks from last byte to new best price (8 if the price is outside the window) |
| Replace | 19 clocks (11 or 15 if a price is outside the window) |
| Clock speed, 5 placement runs | 126 to 139 MHz on a Lattice ECP5-45F, speed grade 8 (tool estimate) |
| Random test | 18,444 results matched a software order book, messages back to back |

Everything here is simulated. It has not run on a physical board.

## Limits

- One stock, 256 price levels of 1 cent starting at a fixed base price.
- 4096 order slots. If two live orders need the same slot, the second is
  dropped and `err_collision` pulses.
- Tested on generated messages, not on a recorded NASDAQ file.
- Input is length-prefixed ITCH messages. There is no Ethernet, UDP or
  MoldUDP64 handling.

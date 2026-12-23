#!/bin/sh
# Turns the design into real FPGA parts and reports size and clock speed.
# Target: Lattice ECP5 LFE5U-45F, speed grade 8. Needs: pip install -r synth/requirements.txt
set -e
cd "$(dirname "$0")/.."
mkdir -p build/synth
yowasp-yosys -q -l build/synth/yosys.log -p "
    read_slang -j 1 --top itch_top rtl/itch_pkg.sv rtl/itch_parser.sv rtl/ram.sv \
        rtl/find_best.sv rtl/order_book.sv rtl/itch_top.sv
    synth_ecp5 -top itch_top -json build/synth/itch_top.json
    stat"
for seed in 1 2 3 4 5; do
    yowasp-nextpnr-ecp5 --45k --package CABGA554 --speed 8 --freq 200 --seed $seed \
        --lpf-allow-unconstrained --timing-allow-fail \
        --json build/synth/itch_top.json > build/synth/pnr_$seed.log 2>&1
    printf "seed %s  " $seed
    grep "Max frequency" build/synth/pnr_$seed.log | tail -1 | grep -oE "[0-9.]+ MHz" | head -1
done
grep -E "TRELLIS_FF|TRELLIS_COMB|DP16KD|MULT18X18D:" build/synth/pnr_1.log | head -4

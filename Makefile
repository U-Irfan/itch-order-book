# make test            run everything on the finished design (rtl/)
# make test SRC=learn  run the same tests on YOUR version (learn/)
# make counter | parser | find | book   run one part (add SRC=learn for yours)
# make synth           report size and clock speed (needs synth/requirements.txt)
# make waves           run the book test and write a waveform to view
SRC ?= rtl
PY  ?= python3
.PHONY: test counter parser find book waves synth clean
test: counter parser find book
counter: ; $(PY) tests/run.py counter $(SRC)
parser:  ; $(PY) tests/run.py parser $(SRC)
find:    ; $(PY) tests/run.py find $(SRC)
book:    ; $(PY) tests/run.py book $(SRC)
waves:   ; WAVES=1 COUNT=50 SEEDS=1 $(PY) tests/run.py book $(SRC)
synth:   ; sh synth/run.sh
clean:   ; rm -rf build tests/__pycache__

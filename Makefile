# tensor-mac: `make` runs everything. Targets: lint sim cocotb formal clean
# `make uvm` is separate: it needs Vivado's simulator (set VIVADO_BIN), so `make` and CI don't run it.
RTL    := $(shell grep -v -e "^\s*\#" -e "^\s*$$" rtl/files.f)
TOPS   := mac pe systolic_array ctrl skew_feeder tile_engine fifo tensor_mac_top
PYTHON ?= python3

# cocotb runs as top[:PARAMS]. Each block runs at its defaults, then at the sizes that matter:
# N=1 (no drain, no delay lines), N=3 (odd size), and N=4 DW=16 K=4 (the fpga-gpu transform unit).
# K=1 is the shortest tile (one-deep buffer); N=4 K=8 is the size quoted in the docs.
COCOTB_RUNS := mac pe \
               systolic_array systolic_array:N=3,K=4 \
               ctrl ctrl:N=1,K=3 ctrl:N=3,K=4 \
               skew_feeder skew_feeder:N=4,DW=16 \
               tile_engine tile_engine:N=1,K=3 tile_engine:N=3,K=4 tile_engine:N=4,DW=16,K=4 \
               fifo fifo:DEPTH=1 fifo:DEPTH=8 \
               tensor_mac_top tensor_mac_top:N=1,K=3 tensor_mac_top:N=2,K=1 tensor_mac_top:N=3,K=4 \
               tensor_mac_top:N=4,K=8 tensor_mac_top:N=4,DW=16,K=4

.PHONY: all lint sim cocotb formal uvm clean
all: lint sim cocotb formal

lint:
	@for t in $(TOPS); do verilator --lint-only -Wall --top-module $$t $(RTL) || exit 1; done
	@for t in ctrl tile_engine tensor_mac_top; do verilator --lint-only -Wall -GN=1 -GK=1 --top-module $$t $(RTL) || exit 1; done
	@echo "lint clean: $(TOPS), and the control path at N=1 K=1"

sim:
	@mkdir -p sim
	iverilog -g2012 -o sim/mac.vvp $(RTL) tb/mac_tb.sv
	vvp -n sim/mac.vvp

cocotb:
	@for run in $(COCOTB_RUNS); do \
	    top=$${run%%:*}; params=$$( [ "$$run" = "$$top" ] || echo "$${run#*:}" ); \
	    echo "=== cocotb $$top $$params"; \
	    (cd dv && MODULE=test_$$top TOPLEVEL=$$top PARAMS=$$params $(PYTHON) sim.py) || exit 1; \
	done

formal:
	cd formal && sby -f --prefix out/mac mac.sby && sby -f --prefix out/fifo fifo.sby

# Corner test once, random test on 5 seeds; `make uvm SEED=7` runs the random test on one.
uvm:
	$(PYTHON) dv/uvm/run.py $(if $(SEED),--seeds $(SEED))

clean:
	rm -rf sim dv/sim_build dv/__pycache__ dv/results.xml formal/out

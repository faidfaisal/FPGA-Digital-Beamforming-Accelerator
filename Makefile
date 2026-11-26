SIM       ?= verilator
VEC       ?= broadside_uniform
BP        ?= 0
PART      ?= xc7a100tcsg324-1
N_CH      ?= 8
PYTHON    ?= python3
SHELL     := /bin/bash

RTL_SRCS  := rtl/bf_pkg.sv \
             rtl/bf_delay_line.sv \
             rtl/bf_cmult.sv \
             rtl/bf_adder_tree.sv \
             rtl/bf_round_sat.sv \
             rtl/bf_axil_regs.sv \
             rtl/bf_out_fifo.sv \
             rtl/bf_core.sv \
             rtl/beamformer_top.sv
TB_SRCS   := tb/tb_beamformer.sv
VEC_DIR   := tests/vectors
CASES     := broadside_uniform steer_p30_hamming_interferer steer_m45_offaxis \
             true_time_delay_chirp saturation_fullscale random_stress
VEC_STAMP := $(VEC_DIR)/.stamp
BUILD     := build

PLUSARGS  := +VEC=$(VEC_DIR)/$(VEC) $(if $(filter 1,$(BP)),+BP,)

.PHONY: all vectors test sim regress lint plots impl clean

all: vectors test regress

vectors: $(VEC_STAMP)

$(VEC_STAMP): model/gen_vectors.py model/beamformer_model.py
	$(PYTHON) model/gen_vectors.py --n-ch $(N_CH)
	@touch $@

test:
	$(PYTHON) -m pytest -q tests

plots:
	$(PYTHON) model/plot_results.py

ifeq ($(SIM),verilator)
SIM_BIN := $(BUILD)/verilator/Vtb_beamformer

$(SIM_BIN): $(RTL_SRCS) $(TB_SRCS)
	verilator --binary --timing --timescale 1ns/1ps -j 0 -Wno-fatal -Wno-WIDTH -Wno-UNUSED \
	    --top-module tb_beamformer --Mdir $(BUILD)/verilator \
	    $(RTL_SRCS) $(TB_SRCS)

sim: $(SIM_BIN) $(VEC_STAMP)
	$(SIM_BIN) $(PLUSARGS)

run_case = $(SIM_BIN) +VEC=$(VEC_DIR)/$(1) $(2)

else ifeq ($(SIM),xsim)
$(BUILD)/xsim/.built: $(RTL_SRCS) $(TB_SRCS)
	mkdir -p $(BUILD)/xsim
	cd $(BUILD)/xsim && xvlog -sv $(addprefix ../../,$(RTL_SRCS) $(TB_SRCS)) && \
	    xelab -debug typical tb_beamformer -s tb_sim
	touch $@

sim: $(BUILD)/xsim/.built $(VEC_STAMP)
	cd $(BUILD)/xsim && xsim tb_sim -R -testplusarg VEC=../../$(VEC_DIR)/$(VEC) \
	    $(if $(filter 1,$(BP)),-testplusarg BP,)

run_case = (cd $(BUILD)/xsim && xsim tb_sim -R -testplusarg VEC=../../$(VEC_DIR)/$(1) $${bp:+-testplusarg BP})
SIM_BIN := $(BUILD)/xsim/.built
endif

regress: $(SIM_BIN) $(VEC_STAMP)
	@mkdir -p $(BUILD)/logs; fail=0; \
	for c in $(CASES); do for bp in "" "+BP"; do \
	    log=$(BUILD)/logs/$$c$${bp:+_bp}.log; \
	    $(call run_case,$$c,$$bp) > $$log 2>&1; \
	    if grep -q '\*\*\* PASS \*\*\*' $$log; then \
	        printf "  \033[32mPASS\033[0m  %-32s %s\n" $$c "$${bp:+(back-pressure)}"; \
	    else \
	        printf "  \033[31mFAIL\033[0m  %-32s %s  -> %s\n" $$c "$${bp:+(back-pressure)}" $$log; fail=1; \
	    fi; \
	done; done; \
	test $$fail -eq 0 && echo "=== all $(words $(CASES)) cases passed in both flow-control modes ==="

lint:
	verilator --lint-only -Wall -Wno-fatal --top-module beamformer_top $(RTL_SRCS)

impl:
	vivado -mode batch -nojournal -nolog -source scripts/vivado_build.tcl \
	    -tclargs $(PART) $(N_CH)

clean:
	rm -rf $(BUILD) $(VEC_DIR) obj_dir *.vcd .Xil xsim.dir *.jou *.log *.pb

# GHDL flow for the SRAM controller.
#
#   make sim           analyse, elaborate and run the self-checking testbench
#   make wave          same, and dump build/tb_sram_controller.ghw for GTKWave
#   make STD=93c sim   use VHDL-93 instead of VHDL-2008
#   make clean

GHDL  ?= ghdl
STD   ?= 08
BUILD := build
TOP   := tb_sram_controller
SRCS  := rtl/sram_controller.vhd tb/tb_sram_controller.vhd

GHDLFLAGS := --std=$(STD) --workdir=$(BUILD)
RUNFLAGS  := --assert-level=error

.PHONY: all analyse sim wave clean

all: sim

$(BUILD):
	mkdir -p $(BUILD)

analyse: | $(BUILD)
	$(GHDL) -a $(GHDLFLAGS) $(SRCS)

sim: analyse
	@$(GHDL) --elab-run $(GHDLFLAGS) $(TOP) $(RUNFLAGS) > $(BUILD)/sim.log 2>&1; \
	  status=$$?; cat $(BUILD)/sim.log; \
	  if [ $$status -ne 0 ]; then echo "Simulation failed (exit $$status)"; exit $$status; fi
	@grep -q "FAILED *= 0" $(BUILD)/sim.log || { echo "Testbench reported failures"; exit 1; }
	@echo "All checks passed."

wave: RUNFLAGS += --wave=$(BUILD)/$(TOP).ghw
wave: sim
	@echo "Waveform written to $(BUILD)/$(TOP).ghw"

clean:
	rm -rf $(BUILD) $(TOP) e~$(TOP).o

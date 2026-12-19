# MacClassic_DE0 Development Guidelines

## Project

This is a mixed Verilog/SystemVerilog/VHDL FPGA project.

Target:
- Quartus II 13.1
- Terasic DE0
- Legacy Altera FPGA toolchain

## HDL conventions

- Declare signals before their first use.
- Preserve existing signal types and widths.
- Do not change functional behavior during cleanup.
- Preserve existing timescale conventions.
- Do not replace vendor-specific primitives.
- Avoid introducing HDL features unsupported by Quartus II 13.1.

## Validation

The authoritative FPGA build is:

quartus_sh --flow compile MacClassic_DE0

SystemVerilog diagnostics can be checked with slang.

The slang file list is generated from Quartus assignments.

## Workflow

1. Inspect the relevant HDL.
2. Propose minimal changes.
3. Modify one module at a time.
4. Run available validation.
5. Review errors.
6. Report the changes and validation results.

Never assume that passing slang guarantees compatibility
with Quartus II 13.1.

Do not modify pin assignments, clock constraints,
or FPGA device configuration without explicit approval.
PROJECT := MacClassic_DE0

.PHONY: vscode-config

vscode-config:
	/opt/altera/13.1/quartus/bin/quartus_sh -t export_sources.tcl $(PROJECT)
	python3 quartus_to_slang.py quartus_sources.tsv

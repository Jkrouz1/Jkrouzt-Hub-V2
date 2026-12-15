# Compatibility entry point: Phase 1 assertions were superseded by the Phase 2 provider integration.
from pathlib import Path
exec((Path(__file__).resolve().parent / 'script_center_phase2_static.py').read_text())

"""Phase lists.

PHASES: everything, Entra then APIM then removals; for rebuilding an environment
from scratch. LIVE_PHASES: what Plan/Apply manages day to day: Entra only. APIM
is edited live in the portal (apim_live), so Apply must never touch it.
"""

from admin_ui import apim_phases, entra_phases
from admin_ui.engine import Phase

PHASES: tuple[Phase, ...] = (
    *entra_phases.PHASES,
    *apim_phases.PHASES,
    *apim_phases.CLEANUP,
    *entra_phases.CLEANUP,
)
LIVE_PHASES: tuple[Phase, ...] = (*entra_phases.PHASES, *entra_phases.CLEANUP)

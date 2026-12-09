"""Phase lists.

PHASES: everything, Entra then APIM then removals, from the config files: only for
rebuilding an environment from scratch. Day to day, Entra and APIM are edited live
in the portal (entra_live, apim_live), so nothing is reconciled.
"""

from admin_ui import apim_phases, entra_phases
from admin_ui.engine import Phase

PHASES: tuple[Phase, ...] = (
    *entra_phases.PHASES,
    *apim_phases.PHASES,
    *apim_phases.CLEANUP,
    *entra_phases.CLEANUP,
)

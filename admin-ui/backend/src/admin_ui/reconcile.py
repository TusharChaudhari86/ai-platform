"""The full ordered list of phases: Entra first (APIM policies need group and app IDs),
then APIM, then removals (routes before the groups and roles they referenced)."""

from admin_ui import apim_phases, entra_phases
from admin_ui.engine import Phase

PHASES: tuple[Phase, ...] = (
    *entra_phases.PHASES,
    *apim_phases.PHASES,
    *apim_phases.CLEANUP,
    *entra_phases.CLEANUP,
)

import asyncio
import logging
from typing import Optional

from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker

from app.core.config import Settings
from app.services.magma.client import MagmaService

logger = logging.getLogger("netra.magma.scheduler")


class MagmaScheduler:
    """Single centralized refresh loop; never polls below 3 seconds and never polls detail endpoints."""

    def __init__(
        self,
        settings: Settings,
        magma_service: MagmaService,
        session_factory: async_sessionmaker[AsyncSession],
    ) -> None:
        self.settings = settings
        self.magma_service = magma_service
        self.session_factory = session_factory
        self._task: Optional[asyncio.Task] = None
        self._stop_event = asyncio.Event()

    def start(self) -> None:
        if not self.settings.magma_scheduler_enabled or not self.settings.magma_credentials_configured:
            return
        if self._task is None or self._task.done():
            self._stop_event.clear()
            self._task = asyncio.create_task(self._run_loop())

    async def stop(self) -> None:
        self._stop_event.set()
        if self._task:
            self._task.cancel()
            try:
                await self._task
            except asyncio.CancelledError:
                pass

    async def _run_loop(self) -> None:
        # Refresh summary caches every 5 minutes, well within MAGMA 60/min and 5000/day limits.
        interval_seconds = max(300, self.settings.magma_min_poll_interval_seconds)
        while not self._stop_event.is_set():
            try:
                async with self.session_factory() as db:
                    await self.magma_service.get_volcano_status(db)
                    await self.magma_service.get_recommendations(db)
            except Exception:
                logger.warning("magma_scheduler_cycle_failed")
            try:
                await asyncio.wait_for(self._stop_event.wait(), timeout=interval_seconds)
            except asyncio.TimeoutError:
                continue

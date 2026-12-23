# -*- coding: utf-8 -*-
"""
Phase A1 (32c) — Real Disk-Quota Monitor.

Shared hosting quotas (e.g. ~2.9 GB on cPanel/CageFS) are not reflected by
`df` / `shutil.disk_usage`, which previously caused `Errno 122` (Disk quota exceeded).

This module:
  * Measures actual byte usage of the configured directory (default: user home `~`)
    via a `du`-style iterative `os.scandir` walk run off the event loop
    (`asyncio.to_thread`), with short-TTL caching so repeated reads never re-walk.
  * Compares usage against `DISK_QUOTA_BYTES` (env, default `2_900_000_000`).
  * Logs one structured line `[Ops][disk] used=... quota=... pct=...` every
    10 minutes (configurable via `DISK_QUOTA_CHECK_INTERVAL_SECONDS`).
  * At >= 85% sends the existing admin Telegram alert (throttled like the
    Iranian Bourse outage monitor); at >= 95% escalates immediately and repeats
    hourly. Sends a recovery notice once usage drops back below 85%.
  * Strictly read-only: NO deletion logic. Never raises unhandled exceptions.
"""
import asyncio
import html
import logging
import os
import time
from pathlib import Path
from typing import Any, Awaitable, Callable, Dict, Optional, Set, Tuple

logger = logging.getLogger("anipricealert.ops")

DEFAULT_DISK_QUOTA_BYTES = 2_900_000_000
DEFAULT_CHECK_INTERVAL_SECONDS = 600.0
DEFAULT_WARN_PCT = 85.0
DEFAULT_CRIT_PCT = 95.0
DEFAULT_WARN_REPEAT_SECONDS = 6 * 3600.0
DEFAULT_CRIT_REPEAT_SECONDS = 3600.0
DEFAULT_CACHE_TTL_SECONDS = 60.0
DEFAULT_INITIAL_DELAY_SECONDS = 5.0


def _env_int(name: str, default: int) -> int:
    raw = os.getenv(name, "").strip()
    if not raw:
        return default
    try:
        val = int(raw)
        return val if val > 0 else default
    except (TypeError, ValueError):
        return default


def _env_float(name: str, default: float) -> float:
    raw = os.getenv(name, "").strip()
    if not raw:
        return default
    try:
        val = float(raw)
        return val if val > 0 else default
    except (TypeError, ValueError):
        return default


def _default_watch_path() -> str:
    configured = os.getenv("DISK_QUOTA_PATH", "").strip()
    if configured:
        return os.path.expanduser(configured)
    try:
        return str(Path.home())
    except Exception:
        return os.getcwd()


def _format_bytes_human(num_bytes: int) -> str:
    if num_bytes >= 1_000_000_000:
        return f"{num_bytes / 1_000_000_000:.2f} GB"
    if num_bytes >= 1_000_000:
        return f"{num_bytes / 1_000_000:.1f} MB"
    if num_bytes >= 1_000:
        return f"{num_bytes / 1_000:.1f} KB"
    return f"{num_bytes} B"


def measure_directory_bytes(root_path: str) -> int:
    """Iteratively sum regular file sizes under `root_path` (`du`-style walk).

    * Never follows symlinks.
    * Deduplicates hard links via `(st_dev, st_ino)`.
    * Swallows per-entry `OSError` / `PermissionError` so transient files or
      restricted directories never raise.
    * Never deletes or modifies anything.
    """
    total = 0
    seen_inodes: Set[Tuple[int, int]] = set()
    stack = [str(root_path)]

    while stack:
        current = stack.pop()
        try:
            with os.scandir(current) as it:
                for entry in it:
                    try:
                        if entry.is_symlink():
                            continue
                        if entry.is_dir(follow_symlinks=False):
                            stack.append(entry.path)
                        elif entry.is_file(follow_symlinks=False):
                            st = entry.stat(follow_symlinks=False)
                            if st.st_ino:
                                key = (st.st_dev, st.st_ino)
                                if key in seen_inodes:
                                    continue
                                seen_inodes.add(key)
                            total += max(0, int(st.st_size))
                    except OSError:
                        continue
        except OSError:
            continue

    return total


class DiskQuotaMonitor:
    """Non-blocking periodic disk-quota monitor with Telegram admin alerts."""

    def __init__(
        self,
        *,
        watch_path: Optional[str] = None,
        quota_bytes: Optional[int] = None,
        interval_seconds: Optional[float] = None,
        warn_pct: float = DEFAULT_WARN_PCT,
        crit_pct: float = DEFAULT_CRIT_PCT,
        warn_repeat_seconds: float = DEFAULT_WARN_REPEAT_SECONDS,
        crit_repeat_seconds: float = DEFAULT_CRIT_REPEAT_SECONDS,
        cache_ttl_seconds: float = DEFAULT_CACHE_TTL_SECONDS,
        initial_delay_seconds: float = DEFAULT_INITIAL_DELAY_SECONDS,
        measure_fn: Optional[Callable[[str], int]] = None,
        notify_fn: Optional[Callable[[str], Awaitable[Any]]] = None,
        clock: Callable[[], float] = time.time,
    ):
        self._watch_path = str(watch_path) if watch_path is not None else _default_watch_path()
        raw_quota = (
            quota_bytes
            if quota_bytes is not None
            else _env_int("DISK_QUOTA_BYTES", DEFAULT_DISK_QUOTA_BYTES)
        )
        self._quota_bytes = max(1, int(raw_quota))
        self._interval = max(
            1.0,
            float(
                interval_seconds
                if interval_seconds is not None
                else _env_float("DISK_QUOTA_CHECK_INTERVAL_SECONDS", DEFAULT_CHECK_INTERVAL_SECONDS)
            ),
        )
        self._warn_pct = float(warn_pct)
        self._crit_pct = max(self._warn_pct, float(crit_pct))
        self._warn_repeat = max(1.0, float(warn_repeat_seconds))
        self._crit_repeat = max(1.0, float(crit_repeat_seconds))
        self._cache_ttl = max(0.0, float(cache_ttl_seconds))
        self._initial_delay = max(0.0, float(initial_delay_seconds))
        self._measure_fn = measure_fn or measure_directory_bytes
        self._notify_fn = notify_fn
        self._clock = clock

        self._running = False
        self._task: Optional[asyncio.Task] = None

        # Measurement cache
        self._cached_used_bytes: Optional[int] = None
        self._cached_at: Optional[float] = None

        # Alert throttle state (mirrors BourseHealthMonitor pattern)
        self._alert_level: Optional[str] = None  # None | "warn" | "crit"
        self._last_alert_at: Optional[float] = None
        self._last_line: Optional[str] = None
        self._last_check_at: Optional[float] = None

    async def _send_alert(self, message: str) -> bool:
        try:
            if self._notify_fn is not None:
                await self._notify_fn(message)
                return True
            from app.notifier.telegram import notify_admin_telegram
            await notify_admin_telegram(message)
            return True
        except Exception as exc:
            logger.warning("[Ops][disk] admin alert send failed: %s", type(exc).__name__)
            return False

    async def _get_used_bytes(self, now: float, *, force_refresh: bool = False) -> Optional[int]:
        if (
            not force_refresh
            and self._cached_used_bytes is not None
            and self._cached_at is not None
            and self._cache_ttl > 0
            and (now - self._cached_at) < self._cache_ttl
        ):
            return self._cached_used_bytes

        try:
            used = await asyncio.to_thread(self._measure_fn, self._watch_path)
            used_int = max(0, int(used))
            self._cached_used_bytes = used_int
            self._cached_at = now
            return used_int
        except asyncio.CancelledError:
            raise
        except Exception as exc:
            logger.warning("[Ops][disk] measurement failed: %s", type(exc).__name__)
            return None

    async def check_once(self, *, force_refresh: bool = False) -> Dict[str, Any]:
        """Measure usage (off-thread, cached), emit `[Ops][disk]` log, and alert if >=85% / >=95%.

        Never raises unhandled exceptions (except `asyncio.CancelledError`).
        """
        try:
            now = float(self._clock())
            used = await self._get_used_bytes(now, force_refresh=force_refresh)
            if used is None:
                line = f"[Ops][disk] used=error quota={self._quota_bytes} pct=unknown"
                self._last_line = line
                self._last_check_at = now
                logger.warning("%s", line)
                return {
                    "ok": False,
                    "used_bytes": None,
                    "quota_bytes": self._quota_bytes,
                    "pct": None,
                    "level": "error",
                    "alert_triggered": False,
                    "recovery_sent": False,
                    "line": line,
                }

            pct = round((used / self._quota_bytes) * 100.0, 2)
            if pct >= self._crit_pct:
                level = "crit"
            elif pct >= self._warn_pct:
                level = "warn"
            else:
                level = "ok"

            alert_triggered = False
            recovery_sent = False

            if level in ("warn", "crit"):
                repeat_window = self._crit_repeat if level == "crit" else self._warn_repeat
                escalated = (level == "crit" and self._alert_level != "crit")
                should_notify = (
                    self._alert_level is None
                    or escalated
                    or self._last_alert_at is None
                    or (now - self._last_alert_at) >= repeat_window
                )
                if should_notify:
                    severity_fa = "بحرانی (≥۹۵٪)" if level == "crit" else "هشدار (≥۸۵٪)"
                    icon = "🚨" if level == "crit" else "⚠️"
                    free_bytes = max(0, self._quota_bytes - used)
                    msg = (
                        f"{icon} <b>هشدار سهمیه دیسک سرور ANI PriceAlert — {severity_fa}</b>\n"
                        f"<blockquote>"
                        f"مصرف فعلی: <code>{html.escape(_format_bytes_human(used))}</code> "
                        f"از <code>{html.escape(_format_bytes_human(self._quota_bytes))}</code> "
                        f"(<code>{pct:.1f}%</code>)\n"
                        f"فضای باقیمانده تقریبی: <code>{html.escape(_format_bytes_human(free_bytes))}</code>\n"
                        f"بررسی سریع روی سرور: <code>du -sh ~/* ~/.* 2&gt;/dev/null | sort -hr | head -n 10</code>"
                        f"</blockquote>"
                    )
                    if await self._send_alert(msg):
                        self._alert_level = level
                        self._last_alert_at = now
                        alert_triggered = True
            else:
                if self._alert_level is not None:
                    msg = (
                        f"✅ <b>بازیابی فضای دیسک سرور ANI PriceAlert</b>\n"
                        f"<blockquote>"
                        f"مصرف فعلی به <code>{html.escape(_format_bytes_human(used))}</code> "
                        f"از <code>{html.escape(_format_bytes_human(self._quota_bytes))}</code> "
                        f"(<code>{pct:.1f}%</code>) کاهش یافت."
                        f"</blockquote>"
                    )
                    if await self._send_alert(msg):
                        recovery_sent = True
                    self._alert_level = None
                    self._last_alert_at = None

            line = f"[Ops][disk] used={used} quota={self._quota_bytes} pct={pct:.1f}%"
            self._last_line = line
            self._last_check_at = now
            logger.info("%s", line)

            return {
                "ok": True,
                "used_bytes": used,
                "quota_bytes": self._quota_bytes,
                "pct": pct,
                "level": level,
                "alert_triggered": alert_triggered,
                "recovery_sent": recovery_sent,
                "line": line,
            }
        except asyncio.CancelledError:
            raise
        except Exception as exc:
            logger.warning("[Ops][disk] unexpected error in check_once: %s", type(exc).__name__)
            return {
                "ok": False,
                "used_bytes": None,
                "quota_bytes": self._quota_bytes,
                "pct": None,
                "level": "error",
                "alert_triggered": False,
                "recovery_sent": False,
                "line": f"[Ops][disk] used=error quota={self._quota_bytes} pct=unknown",
            }

    def status(self) -> Dict[str, Any]:
        return {
            "running": self._running,
            "watch_path": self._watch_path,
            "quota_bytes": self._quota_bytes,
            "interval_seconds": self._interval,
            "cached_used_bytes": self._cached_used_bytes,
            "alert_level": self._alert_level,
            "last_alert_at": self._last_alert_at,
            "last_check_at": self._last_check_at,
            "last_line": self._last_line,
        }

    async def _loop(self) -> None:
        if self._initial_delay > 0:
            await asyncio.sleep(self._initial_delay)
        while self._running:
            try:
                await self.check_once(force_refresh=True)
            except asyncio.CancelledError:
                raise
            except Exception as exc:
                logger.warning("[Ops][disk] monitor loop error: %s", type(exc).__name__)
            await asyncio.sleep(self._interval)

    def start(self) -> bool:
        if self._running:
            return True
        try:
            self._running = True
            self._task = asyncio.create_task(self._loop())
            logger.info(
                "[Ops][disk] monitor started (quota=%d, interval=%.0fs)",
                self._quota_bytes,
                self._interval,
            )
            return True
        except Exception as exc:
            self._running = False
            logger.warning("[Ops][disk] failed to start monitor: %s", type(exc).__name__)
            return False

    async def stop(self) -> None:
        self._running = False
        task, self._task = self._task, None
        if task and not task.done():
            task.cancel()
            await asyncio.gather(task, return_exceptions=True)


DISK_QUOTA_MONITOR: Optional[DiskQuotaMonitor] = None


def get_disk_quota_monitor() -> DiskQuotaMonitor:
    global DISK_QUOTA_MONITOR
    if DISK_QUOTA_MONITOR is None:
        DISK_QUOTA_MONITOR = DiskQuotaMonitor()
    return DISK_QUOTA_MONITOR


def start_disk_quota_monitor() -> bool:
    if os.getenv("DISK_QUOTA_ENABLED", "true").strip().lower() in ("0", "false", "no", "off"):
        return False
    try:
        return get_disk_quota_monitor().start()
    except Exception as exc:
        logger.warning("[Ops][disk] start_disk_quota_monitor failed: %s", type(exc).__name__)
        return False


async def stop_disk_quota_monitor() -> None:
    if DISK_QUOTA_MONITOR is not None:
        try:
            await DISK_QUOTA_MONITOR.stop()
        except Exception:
            pass

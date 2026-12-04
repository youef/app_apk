import asyncio
import os
import re
import secrets
import hmac
import shutil
import time
import logging
from urllib.parse import quote
from pathlib import Path
from typing import Any

from fastapi import FastAPI, HTTPException, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import StreamingResponse
from pydantic import BaseModel, Field

try:
    import libtorrent as lt
except Exception as exc:  # surfaced by /health
    lt = None
    LIBTORRENT_ERROR = str(exc)
else:
    LIBTORRENT_ERROR = None

APP_NAME = "Al Ezz Torrent Backend"
DATA_DIR = Path(os.getenv("TORRENT_DATA_DIR", "/tmp/alezz-torrents"))
DATA_DIR.mkdir(parents=True, exist_ok=True)
MAX_ACTIVE = max(1, int(os.getenv("MAX_ACTIVE_TORRENTS", "2")))
IDLE_TTL = max(300, int(os.getenv("TORRENT_IDLE_TTL", "1800")))
MAX_MAGNET_LENGTH = 12_000
API_KEY = os.getenv("API_KEY", "")
CHUNK_SIZE = 256 * 1024
logger = logging.getLogger('alezz.torrent')
JOBS: dict[str, dict[str, Any]] = {}
LOCK = asyncio.Lock()

app = FastAPI(title=APP_NAME, version="1.0.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=[
        "https://youef.github.io",
        "http://localhost",
        "http://127.0.0.1",
    ],
    allow_methods=["GET", "POST", "DELETE", "OPTIONS"],
    allow_headers=["Content-Type", "Range", "X-API-Key"],
    expose_headers=["Accept-Ranges", "Content-Length", "Content-Range"],
)


class AddTorrent(BaseModel):
    magnet: str = Field(min_length=20, max_length=MAX_MAGNET_LENGTH)


def _authorize(request: Request) -> None:
    if not API_KEY:
        raise HTTPException(503, "الخادم غير مضبوط بمفتاح وصول")
    supplied = request.headers.get("x-api-key", "")
    if not hmac.compare_digest(supplied, API_KEY):
        raise HTTPException(401, "مفتاح الوصول غير صحيح")


def _require_engine() -> None:
    if lt is None:
        raise HTTPException(503, f"libtorrent unavailable: {LIBTORRENT_ERROR}")


def _client_ip(request: Request) -> str:
    # Render terminates the public connection at its proxy. Use the client
    # address forwarded by the platform proxy, not request.client.host
    # (an internal proxy IP shared by many visitors).
    forwarded = request.headers.get("x-forwarded-for", "").split(",", 1)[0].strip()
    return forwarded or (request.client.host if request.client else "unknown")


def _safe_name(name: str) -> str:
    return Path(name).name.replace("\\", "_")


def _torrent_status(job: dict[str, Any]) -> dict[str, Any]:
    handle = job["handle"]
    try:
        status = handle.status()
        result = {
            "id": job["id"],
            "stream_key": job["stream_key"],
            "state": "downloading" if status.has_metadata else "metadata",
            "name": status.name or job.get("name") or "جارٍ قراءة البيانات",
            "progress": round(float(status.progress) * 100, 2),
            "download_speed": int(status.download_rate),
            "upload_speed": int(status.upload_rate),
            "peers": int(status.num_peers),
            "total_size": int(status.total_wanted),
            "error": str(status.errc) if getattr(status, "errc", None) else None,
            "last_seen": int(job["last_seen"]),
        }
        if status.has_metadata:
            ti = handle.get_torrent_info()
            result["files"] = [
                {
                    "index": i,
                    "name": _safe_name(ti.files().file_path(i)),
                    "size": int(ti.files().file_size(i)),
                }
                for i in range(ti.num_files())
                if ti.files().file_size(i) > 0
            ]
        return result
    except Exception as exc:
        return {"id": job["id"], "state": "error", "error": str(exc)}


async def _cleanup_loop() -> None:
    while True:
        await asyncio.sleep(60)
        now = time.time()
        async with LOCK:
            expired = [
                key for key, job in JOBS.items()
                if now - job["last_seen"] > IDLE_TTL
            ]
            for key in expired:
                job = JOBS.pop(key, None)
                if job:
                    try:
                        job["handle"].pause()
                        job["session"].remove_torrent(job["handle"])
                    except Exception:
                        pass
                    shutil.rmtree(job["path"], ignore_errors=True)


@app.on_event("startup")
async def startup() -> None:
    asyncio.create_task(_cleanup_loop())


@app.get("/")
async def root() -> dict[str, str]:
    return {
        "service": APP_NAME,
        "status": "online",
        "docs": "/docs",
        "health": "/health",
    }


@app.get("/health")
async def health() -> dict[str, Any]:
    return {
        "ok": lt is not None,
        "libtorrent": getattr(lt, "__version__", None) if lt else None,
        "error": LIBTORRENT_ERROR,
        "active_torrents": len(JOBS),
        "max_active_torrents": MAX_ACTIVE,
    }


@app.post("/api/torrents")
async def add_torrent(payload: AddTorrent, request: Request) -> dict[str, Any]:
    _authorize(request)
    _require_engine()
    magnet = payload.magnet.strip()
    if not magnet.lower().startswith("magnet:?") or "xt=urn:btih:" not in magnet.lower():
        raise HTTPException(400, "رابط Magnet غير صالح")
    # Keep the public demo conservative; reject obvious non-magnet payloads.
    if len(magnet) > MAX_MAGNET_LENGTH:
        raise HTTPException(413, "رابط Magnet طويل جدًا")

    async with LOCK:
        active_for_ip = sum(1 for j in JOBS.values() if j["ip"] == _client_ip(request))
        if active_for_ip >= 1:
            raise HTTPException(429, "يوجد طلب تورنت نشط لهذا الاتصال؛ احذف الطلب السابق أولًا")
        if len(JOBS) >= MAX_ACTIVE:
            raise HTTPException(503, "وصلت الخدمة المجانية إلى الحد الأقصى للمهام النشطة")

        job_id = secrets.token_urlsafe(18)
        job_path = DATA_DIR / job_id
        job_path.mkdir(parents=True, exist_ok=True)
        settings = {
            "listen_interfaces": "0.0.0.0:6881",
            "enable_dht": True,
            "enable_lsd": True,
            "enable_upnp": False,
            "enable_natpmp": False,
            "connections_limit": 80,
        }
        session = lt.session(settings)
        try:
            params = lt.parse_magnet_uri(magnet)
            params.save_path = str(job_path)
            params.storage_mode = lt.storage_mode_t.storage_mode_sparse
            handle = session.add_torrent(params)
        except Exception as exc:
            shutil.rmtree(job_path, ignore_errors=True)
            raise HTTPException(400, f"تعذر إضافة التورنت: {exc}") from exc

        JOBS[job_id] = {
            "id": job_id,
            "stream_key": secrets.token_urlsafe(24),
            "session": session,
            "handle": handle,
            "path": job_path,
            "ip": _client_ip(request),
            "created": time.time(),
            "last_seen": time.time(),
            "name": "",
            "magnet": magnet,
        }
    return {"id": job_id, "state": "metadata", "poll": f"/api/torrents/{job_id}"}


@app.get("/api/torrents")
async def list_torrents(request: Request) -> dict[str, Any]:
    """List active in-memory torrent jobs for the authenticated owner."""
    _authorize(request)
    items = []
    for job in list(JOBS.values()):
        item = _torrent_status(job)
        item["created"] = int(job.get("created", 0))
        item["magnet"] = job.get("magnet", "")
        items.append(item)
    items.sort(key=lambda item: item.get("created", 0), reverse=True)
    return {"items": items, "active": len(items), "limit": MAX_ACTIVE}


@app.get("/api/torrents/{job_id}")
async def get_torrent(job_id: str, request: Request) -> dict[str, Any]:
    _authorize(request)
    job = JOBS.get(job_id)
    if not job:
        raise HTTPException(404, "المهمة غير موجودة أو انتهت صلاحيتها")
    job["last_seen"] = time.time()
    return _torrent_status(job)


def _parse_range(range_header: str | None, size: int) -> tuple[int, int]:
    if not range_header:
        return 0, size - 1
    match = re.fullmatch(r"bytes=(\d*)-(\d*)", range_header.strip())
    if not match:
        raise HTTPException(416, "نطاق bytes غير صالح")
    left, right = match.groups()
    if not left and not right:
        raise HTTPException(416, "نطاق bytes فارغ")
    if not left:
        length = min(int(right), size)
        return max(0, size - length), size - 1
    start = int(left)
    end = min(int(right), size - 1) if right else size - 1
    if start >= size or end < start:
        raise HTTPException(416, "النطاق خارج حجم الملف")
    return start, end


async def _wait_for_piece(handle: Any, piece: int, timeout: float = 900) -> None:
    started = time.monotonic()
    while not handle.have_piece(piece):
        if time.monotonic() - started > timeout:
            raise RuntimeError("انتهت مهلة انتظار جزء الفيديو من الأقران")
        status = handle.status()
        if status.is_seeding or status.progress >= 1.0:
            return
        await asyncio.sleep(0.25)


@app.get("/api/torrents/{job_id}/files/{file_index}/stream")
async def stream_file(job_id: str, file_index: int, request: Request, download: bool = False):
    _require_engine()
    job = JOBS.get(job_id)
    if not job:
        raise HTTPException(404, "المهمة غير موجودة أو انتهت صلاحيتها")
    stream_key = request.query_params.get("stream_key", "")
    if not hmac.compare_digest(stream_key, job["stream_key"]):
        raise HTTPException(401, "رابط البث غير صالح")
    handle = job["handle"]
    if not handle.status().has_metadata:
        raise HTTPException(425, "بيانات التورنت لم تكتمل بعد")
    ti = handle.get_torrent_info()
    if file_index < 0 or file_index >= ti.num_files():
        raise HTTPException(404, "الملف غير موجود")
    fs = ti.files()
    size = int(fs.file_size(file_index))
    if size <= 0:
        raise HTTPException(404, "الملف فارغ")
    start, end = _parse_range(request.headers.get("range"), size)
    file_offset = int(fs.file_offset(file_index))
    piece_length = int(ti.piece_length())
    handle.file_priority(file_index, 7)
    # Honor browser byte-range requests (including seeks) instead of forcing
    # the torrent to download strictly from byte zero.
    handle.set_sequential_download(False)
    job["last_seen"] = time.time()
    path = job["path"] / fs.file_path(file_index)

    async def body():
        cursor = start
        try:
            while cursor <= end:
                piece = (file_offset + cursor) // piece_length
                # Prioritize the requested piece and a small read-ahead window.
                handle.piece_priority(piece, 7)
                for ahead in range(1, 4):
                    if piece + ahead < ti.num_pieces():
                        handle.piece_priority(piece + ahead, 6)
                started_wait = time.monotonic()
                await _wait_for_piece(handle, piece)
                piece_end = min(end + 1, ((file_offset + cursor) // piece_length + 1) * piece_length - file_offset)
                count = min(CHUNK_SIZE, piece_end - cursor)
                with open(path, "rb") as source:
                    source.seek(cursor)
                    data = source.read(count)
                if not data:
                    # libtorrent may report a completed piece just before the
                    # storage layer has flushed its bytes to disk.
                    await asyncio.sleep(0.15)
                    if time.monotonic() - started_wait > 30:
                        raise RuntimeError("انتهت مهلة انتظار كتابة جزء الفيديو على القرص")
                    continue
                yield data
                cursor += len(data)
                job["last_seen"] = time.time()
        except asyncio.CancelledError:
            raise
        except Exception:
            # Do not silently disguise an interrupted stream as a successful EOF.
            logger.exception("Torrent stream failed for job %s, file %s", job_id, file_index)
            raise

    file_name = _safe_name(fs.file_path(file_index))
    encoded_name = quote(file_name, safe="")
    fallback_name = re.sub(r"[^A-Za-z0-9._-]", "_", file_name) or "video"
    disposition = "attachment" if download else "inline"
    headers = {
        "Accept-Ranges": "bytes",
        "Content-Length": str(end - start + 1),
        "Content-Disposition": f"{disposition}; filename=\"{fallback_name}\"; filename*=UTF-8''{encoded_name}",
        "Cache-Control": "no-store, no-cache, must-revalidate",
        "X-Content-Type-Options": "nosniff",
    }
    status_code = 206 if request.headers.get("range") else 200
    if status_code == 206:
        headers["Content-Range"] = f"bytes {start}-{end}/{size}"
    extension = Path(file_name).suffix.lower()
    media_types = {
        ".mp4": "video/mp4",
        ".m4v": "video/mp4",
        ".mov": "video/quicktime",
        ".mkv": "video/x-matroska",
        ".webm": "video/webm",
        ".ogv": "video/ogg",
        ".ogg": "video/ogg",
        ".3gp": "video/3gpp",
    }
    media_type = media_types.get(extension, "application/octet-stream")
    return StreamingResponse(body(), status_code=status_code, headers=headers, media_type=media_type)


@app.delete("/api/torrents/{job_id}")
async def delete_torrent(job_id: str, request: Request) -> dict[str, str]:
    _authorize(request)
    async with LOCK:
        job = JOBS.pop(job_id, None)
        if not job:
            raise HTTPException(404, "المهمة غير موجودة")
        try:
            job["handle"].pause()
            job["session"].remove_torrent(job["handle"])
        except Exception:
            pass
        shutil.rmtree(job["path"], ignore_errors=True)
    return {"status": "removed"}

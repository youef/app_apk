FROM debian:bookworm-slim

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    PORT=10000 \
    TORRENT_DATA_DIR=/tmp/alezz-torrents

RUN apt-get update && apt-get install -y --no-install-recommends \
    python3 python3-pip python3-libtorrent ca-certificates \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app
COPY requirements.txt .
RUN python3 -m pip install --no-cache-dir --break-system-packages -r requirements.txt

COPY app.py .
RUN mkdir -p /data/torrents && chmod 777 /data/torrents

EXPOSE 7860
CMD ["sh", "-c", "python3 -m uvicorn app:app --host 0.0.0.0 --port \\"${PORT:-10000}\\""]

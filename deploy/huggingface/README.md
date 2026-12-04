---
title: Al Ezz Torrent Stream Backend
emoji: 🎬
colorFrom: blue
colorTo: purple
sdk: docker
app_port: 7860
pinned: false
---

# Al Ezz — Python torrent streaming backend

A small FastAPI + libtorrent service for torrents you are authorized to access.

## API

- `GET /` — service information
- `GET /health` — health and libtorrent availability
- `POST /api/torrents` with JSON `{"magnet":"magnet:..."}` — create a torrent job
- `GET /api/torrents/{id}` — metadata and progress
- `GET /api/torrents/{id}/files/{file_index}/stream` — HTTP byte-range stream
- `DELETE /api/torrents/{id}` — remove a job

## Limits

This is intended for low-volume personal use. The service limits active torrents, expires idle jobs, and caps metadata size. Free Spaces may sleep, restart, or have ephemeral storage. Peer connectivity and streaming are not guaranteed; outbound UDP/TCP tracker and peer traffic may be restricted by the hosting platform. Do not treat this as permanent storage or a public torrent proxy.

Only use content and sources you have the right to access. No DRM or subscription bypass.

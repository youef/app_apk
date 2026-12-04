# Al Ezz Python torrent backend (Render free)

FastAPI + libtorrent service. Deploy this folder as a Docker web service on Render's Free plan.

- Dockerfile: `Dockerfile`
- App: `app.py`
- Health: `/health`
- API docs: `/docs`

This is a low-volume experiment. Free Render web services sleep after 15 minutes without inbound traffic, wake-up takes about a minute, and local disk is ephemeral. The free tier has 750 instance-hours per workspace/month. High service-initiated traffic can cause suspension; torrent traffic is therefore not guaranteed to be suitable. Do not attach a paid disk or select a paid compute plan.

Use only torrents and content you are authorized to access. No DRM or subscription bypass.

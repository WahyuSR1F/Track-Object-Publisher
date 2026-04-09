#!/usr/bin/env python3
"""
Track Object Publisher Service (WebSocket)
==========================================
Memancarkan koordinat "Track Object" (Kawan/Lawan) secara konstan
ke semua subscriber yang terhubung via WebSocket.

Format data yang dipancarkan:
{
    "id": "TRK-001",
    "type": "FRIENDLY" | "HOSTILE",
    "callsign": "ALPHA-1",
    "latitude": -6.2088,
    "longitude": 106.8456,
    "altitude_ft": 35000,
    "heading_deg": 270.5,
    "speed_knots": 450,
    "timestamp": "2026-04-09T12:00:00Z"
}
"""

import asyncio
import json
import logging
import os
import random
import signal
import sys
import time
from datetime import datetime, timezone
from typing import Set

import websockets
from websockets.server import WebSocketServerProtocol

# ---------------------------------------------------------------------------
# Configuration
# ---------------------------------------------------------------------------
HOST = os.getenv("WS_HOST", "0.0.0.0")
PORT = int(os.getenv("WS_PORT", "8765"))
PUBLISH_INTERVAL = float(os.getenv("PUBLISH_INTERVAL", "1.0"))  # seconds
LOG_LEVEL = os.getenv("LOG_LEVEL", "INFO").upper()

# ---------------------------------------------------------------------------
# Logging
# ---------------------------------------------------------------------------
logging.basicConfig(
    level=getattr(logging, LOG_LEVEL, logging.INFO),
    format="%(asctime)s [%(levelname)s] %(name)s: %(message)s",
    datefmt="%Y-%m-%dT%H:%M:%S%z",
)
logger = logging.getLogger("track-publisher")

# ---------------------------------------------------------------------------
# Track Object Data Generator
# ---------------------------------------------------------------------------
TRACK_OBJECTS = [
    {"id": "TRK-001", "type": "FRIENDLY", "callsign": "ALPHA-1",
     "lat": -6.2088, "lon": 106.8456, "alt": 35000, "hdg": 270.0, "spd": 450},
    {"id": "TRK-002", "type": "FRIENDLY", "callsign": "BRAVO-2",
     "lat": -6.9175, "lon": 107.6191, "alt": 28000, "hdg": 90.0, "spd": 420},
    {"id": "TRK-003", "type": "HOSTILE", "callsign": "BANDIT-1",
     "lat": -7.2575, "lon": 112.7521, "alt": 40000, "hdg": 180.0, "spd": 520},
    {"id": "TRK-004", "type": "HOSTILE", "callsign": "BANDIT-2",
     "lat": -8.6500, "lon": 115.2167, "alt": 32000, "hdg": 315.0, "spd": 480},
    {"id": "TRK-005", "type": "FRIENDLY", "callsign": "CHARLIE-3",
     "lat": -5.1477, "lon": 119.4327, "alt": 25000, "hdg": 45.0, "spd": 380},
]


def generate_track_update() -> list[dict]:
    """Generate simulated track coordinate updates."""
    updates = []
    for track in TRACK_OBJECTS:
        # Simulate movement with small random deltas
        track["lat"] += random.uniform(-0.005, 0.005)
        track["lon"] += random.uniform(-0.005, 0.005)
        track["alt"] += random.randint(-200, 200)
        track["hdg"] = (track["hdg"] + random.uniform(-5.0, 5.0)) % 360
        track["spd"] += random.randint(-10, 10)
        track["spd"] = max(200, min(600, track["spd"]))
        track["alt"] = max(5000, min(50000, track["alt"]))

        updates.append({
            "id": track["id"],
            "type": track["type"],
            "callsign": track["callsign"],
            "latitude": round(track["lat"], 6),
            "longitude": round(track["lon"], 6),
            "altitude_ft": track["alt"],
            "heading_deg": round(track["hdg"], 1),
            "speed_knots": track["spd"],
            "timestamp": datetime.now(timezone.utc).isoformat(),
        })
    return updates


# ---------------------------------------------------------------------------
# WebSocket Server
# ---------------------------------------------------------------------------
SUBSCRIBERS: Set[WebSocketServerProtocol] = set()


async def register(ws: WebSocketServerProtocol) -> None:
    """Register a new subscriber."""
    SUBSCRIBERS.add(ws)
    peer = ws.remote_address
    logger.info("Subscriber connected: %s (total: %d)", peer, len(SUBSCRIBERS))


async def unregister(ws: WebSocketServerProtocol) -> None:
    """Unregister a disconnected subscriber."""
    SUBSCRIBERS.discard(ws)
    logger.info("Subscriber disconnected (total: %d)", len(SUBSCRIBERS))


async def handler(ws: WebSocketServerProtocol, path: str = "/") -> None:
    """Handle incoming WebSocket connections."""
    await register(ws)
    try:
        # Keep connection alive; listen for pong / close frames
        async for message in ws:
            # Echo ping or ignore; this is a publish-only service
            logger.debug("Received from client: %s", message)
    except websockets.exceptions.ConnectionClosed:
        pass
    finally:
        await unregister(ws)


async def publisher() -> None:
    """Continuously publish track data to all subscribers."""
    while True:
        if SUBSCRIBERS:
            tracks = generate_track_update()
            payload = json.dumps({"tracks": tracks})
            # Broadcast to all subscribers concurrently
            stale: list[WebSocketServerProtocol] = []
            for ws in SUBSCRIBERS.copy():
                try:
                    await ws.send(payload)
                except websockets.exceptions.ConnectionClosed:
                    stale.append(ws)
            for ws in stale:
                await unregister(ws)
            logger.debug("Published %d tracks to %d subscribers",
                         len(tracks), len(SUBSCRIBERS))
        await asyncio.sleep(PUBLISH_INTERVAL)


async def health_endpoint(ws: WebSocketServerProtocol, path: str = "/") -> None:
    """Minimal health response for internal checks."""
    pass  # handled in main handler


# ---------------------------------------------------------------------------
# Graceful Shutdown
# ---------------------------------------------------------------------------
shutdown_event = asyncio.Event()


def _signal_handler(sig, frame):
    logger.info("Received signal %s — initiating graceful shutdown…", sig)
    shutdown_event.set()


# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------
async def main() -> None:
    signal.signal(signal.SIGTERM, _signal_handler)
    signal.signal(signal.SIGINT, _signal_handler)

    logger.info("Starting Track Publisher on ws://%s:%d", HOST, PORT)

    async with websockets.serve(handler, HOST, PORT):
        # Start background publisher
        pub_task = asyncio.create_task(publisher())
        logger.info("Track Publisher is READY — streaming %d objects every %.1fs",
                     len(TRACK_OBJECTS), PUBLISH_INTERVAL)
        # Wait for shutdown signal
        await shutdown_event.wait()
        pub_task.cancel()
        logger.info("Track Publisher shut down gracefully.")


if __name__ == "__main__":
    asyncio.run(main())

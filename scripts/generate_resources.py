#!/usr/bin/env python3
"""Собирает встроенные ресурсы приложения из сохранённых страниц pass.rw.by.

Исходники — компактные JSON-выгрузки DOM в research/raw/route_*.json (папка
research/ не коммитится). Скрипт не ходит в сеть и не маскирует снимок под live:
все сегменты получают dataStatus="manual", dataMethod="bundled".
"""
from __future__ import annotations

import glob
import json
import os
import re
from datetime import datetime, timedelta, timezone
from urllib.parse import urlencode

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW = os.path.join(ROOT, "research", "raw")
OUT = os.path.join(ROOT, "Punktir", "Resources")

MINSK = timezone(timedelta(hours=3))
STATIONS = {
    "S": {"id": "svetlogorsk", "name": "Светлогорск-на-Березине", "shortName": "Светлогорск",
          "expressCode": "2100217", "latitude": 52.6309390, "longitude": 29.7149888, "city": "Светлогорск"},
    "Z": {"id": "zhlobin", "name": "Жлобин", "shortName": "Жлобин",
          "expressCode": "2100080", "latitude": 52.8901755, "longitude": 30.0367368, "city": "Жлобин"},
    "K": {"id": "kalinkovichi", "name": "Калинковичи", "shortName": "Калинковичи",
          "expressCode": "2100090", "latitude": 52.1389775, "longitude": 29.3134736, "city": "Калинковичи"},
    "G": {"id": "gomel", "name": "Гомель", "shortName": "Гомель",
          "expressCode": "2100100", "latitude": 52.4306959, "longitude": 30.9907826, "city": "Гомель"},
}
ALLOWED_TYPES = {
    "regional_economy", "regional_business", "interregional_economy",
    "interregional_business", "international",
}
FILE_RE = re.compile(r"^route_([SZKG])_([SZKG])_(\d{4}-\d{2}-\d{2})\.json$")


def parse_hhmm(value: str) -> int:
    match = re.search(r"(\d{1,2}):(\d{2})", value or "")
    if not match:
        return 0
    hour, minute = int(match.group(1)), int(match.group(2))
    return hour * 60 + minute


def iso(moment: datetime) -> str:
    return moment.astimezone(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")


def route_url(from_station: dict, to_station: dict, day_key: str) -> str:
    query = urlencode({
        "from": from_station["name"], "from_exp": from_station["expressCode"], "from_esr": "",
        "to": to_station["name"], "to_exp": to_station["expressCode"], "to_esr": "",
        "date": day_key,
    })
    return f"https://pass.rw.by/ru/route/?{query}"


def normalize_fares(raw_fares: list) -> list:
    fares = []
    last_name = ""
    for raw in raw_fares:
        name = (raw.get("name") or "").strip()
        if name:
            last_name = name
        else:
            name = last_name
        price = raw.get("price")
        if price is None or not isinstance(price, (int, float)):
            continue
        seats_known = bool(raw.get("seatsKnown"))
        if seats_known and raw.get("seats") is None:
            seats_known = False
        seats = int(max(0, raw.get("seats"))) if seats_known and raw.get("seats") is not None else None
        if not name:
            name = "Полный" if not seats_known else "Место"
        rounded_price = round(float(price), 2)
        merged = next(
            (
                existing for existing in fares
                if existing["name"].casefold() == name.casefold()
                and abs(existing["price"] - rounded_price) < 0.005
            ),
            None,
        )
        if merged is not None:
            merged["seatsKnown"] = merged["seatsKnown"] or seats_known
            if merged["seatsKnown"]:
                merged["seats"] = (merged["seats"] or 0) + (seats or 0)
            continue
        fares.append({
            "name": name,
            "price": rounded_price,
            "seats": seats,
            "seatsKnown": seats_known,
            "currency": raw.get("currency") or "BYN",
        })
    return fares


def build() -> dict:
    raw_files = sorted(glob.glob(os.path.join(RAW, "route_*.json")))
    if not raw_files:
        raise SystemExit("Нет файлов research/raw/route_*.json — сначала соберите снимки страниц.")

    segments = []
    captured_at = []
    skipped = 0

    for path in raw_files:
        name = os.path.basename(path)
        match = FILE_RE.match(name)
        if not match:
            continue
        a, b, day_key = match.groups()
        from_station, to_station = STATIONS[a], STATIONS[b]
        with open(path, encoding="utf-8") as handle:
            payload = json.load(handle)
        stamped = payload.get("capturedAt")
        fetched = datetime.fromisoformat(stamped.replace("Z", "+00:00")) if stamped else datetime.now(timezone.utc)
        captured_at.append(fetched)
        day_start = datetime.strptime(day_key, "%Y-%m-%d").replace(tzinfo=MINSK)
        url = route_url(from_station, to_station, day_key)

        for row in payload.get("rows", []):
            number = (row.get("number") or "").strip()
            dep_minutes = parse_hhmm(row.get("dep", ""))
            duration = int(row.get("durationMin") or 0)
            if duration <= 0:
                arr_minutes = parse_hhmm(row.get("arr", ""))
                duration = arr_minutes - dep_minutes if arr_minutes > dep_minutes else arr_minutes + 24 * 60 - dep_minutes
            if not number or dep_minutes <= 0 and (row.get("dep") or "").strip()[:2] not in ("00", "0:"):
                skipped += 1
                continue
            if duration <= 0:
                skipped += 1
                continue
            departure = day_start + timedelta(minutes=dep_minutes)
            arrival = departure + timedelta(minutes=duration)
            fares = normalize_fares(row.get("fares") or [])
            train_type = row.get("trainType") if row.get("trainType") in ALLOWED_TYPES else "other"
            segments.append({
                "id": f"{day_key}-{number}-{from_station['id']}-{to_station['id']}".replace(" ", "_"),
                "trainNumber": number,
                "title": (row.get("title") or "").strip(),
                "fromStationID": from_station["id"],
                "toStationID": to_station["id"],
                "trainType": train_type,
                "departure": iso(departure),
                "arrival": iso(arrival),
                "durationMinutes": duration,
                "fares": fares,
                "ticketSalesAllowed": bool(row.get("ticketSalesAllowed")) and len(fares) > 0,
                "daysDescription": (row.get("days") or "").strip(),
                "dataStatus": "manual",
                "dataMethod": "bundled",
                "fetchedAt": iso(fetched),
                "sourceURL": url,
            })

    # Стабильный порядок и защита от дублей ID.
    unique = {}
    for segment in segments:
        unique[segment["id"]] = segment
    segments = sorted(unique.values(), key=lambda s: (s["departure"], s["trainNumber"], s["id"]))

    snapshot_at = max(captured_at) if captured_at else datetime.now(timezone.utc)
    snapshot = {
        "schemaVersion": 1,
        "source": "Белорусская железная дорога",
        "sourceURL": "https://pass.rw.by/",
        "status": "manual",
        "method": "bundled",
        "fetchedAt": iso(snapshot_at),
        "note": (
            "Встроенный ручной снимок официального расписания pass.rw.by, собран 27.12.2026. "
            "Это не live-данные: наличие мест и цены меняются. Перед покупкой проверяйте информацию на pass.rw.by. "
            "Обновить снимок внутри приложения можно кнопкой «Обновить расписание»."
        ),
        "segments": segments,
    }

    stations = []
    for key in ("S", "Z", "K", "G"):
        station = STATIONS[key]
        stations.append({
            "id": station["id"],
            "name": station["name"],
            "shortName": station["shortName"],
            "expressCode": station["expressCode"],
            "esrCode": None,
            "latitude": station["latitude"],
            "longitude": station["longitude"],
            "city": station["city"],
            "isCustom": False,
        })
    return {"snapshot": snapshot, "stations": stations, "raw_files": len(raw_files), "skipped": skipped}


def main() -> None:
    os.makedirs(OUT, exist_ok=True)
    built = build()
    snapshot = built["snapshot"]
    with open(os.path.join(OUT, "routes.json"), "w", encoding="utf-8", newline="\n") as handle:
        json.dump(snapshot, handle, ensure_ascii=False, indent=2)
        handle.write("\n")
    with open(os.path.join(OUT, "stations.json"), "w", encoding="utf-8", newline="\n") as handle:
        json.dump(built["stations"], handle, ensure_ascii=False, indent=2)
        handle.write("\n")

    print(f"Снимков: {built['raw_files']}, сегментов: {len(snapshot['segments'])}, пропущено строк: {built['skipped']}")
    by_pair = {}
    for segment in snapshot["segments"]:
        key = f"{segment['fromStationID']}->{segment['toStationID']} {segment['departure'][:10]}"
        by_pair[key] = by_pair.get(key, 0) + 1
    for key in sorted(by_pair):
        print(f"  {key}: {by_pair[key]}")
    for station in built["stations"]:
        print("Станция:", station["id"], station["name"], station["expressCode"])


if __name__ == "__main__":
    main()

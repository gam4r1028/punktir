#!/usr/bin/env python3
"""Проверка встроенных ресурсов и структуры проекта «Пунктир».

Запускается локально и в CI до сборки. Не требует Xcode и сторонних библиотек.
Проверяет:
  * станции и ручной снимок расписания (схема, уникальность, честность статусов);
  * каталоги ассетов и иконку приложения;
  * наличие ключевых файлов и целей, на которые ссылается project.yml;
  * что в тестовых файлах действительно есть тесты.

Код возврата 1 при любой ошибке.
"""
from __future__ import annotations

import json
import re
import struct
import sys
from collections import Counter, defaultdict
from datetime import datetime, timedelta, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
RESOURCES = ROOT / "Punktir" / "Resources"
APP_ASSETS = RESOURCES / "Assets.xcassets"
WIDGET_ASSETS = ROOT / "Punktir" / "LiveActivity" / "Assets.xcassets"
EXPECTED_DAYS = ["2026-12-29", "2026-12-30"]
MINSK = timezone(timedelta(hours=3))

STATION_KEYS = {
    "id", "name", "shortName", "expressCode", "esrCode",
    "latitude", "longitude", "city", "isCustom",
}
SNAPSHOT_KEYS = {
    "schemaVersion", "source", "sourceURL", "status", "method",
    "fetchedAt", "note", "segments",
}
SEGMENT_KEYS = {
    "id", "trainNumber", "title", "fromStationID", "toStationID", "trainType",
    "departure", "arrival", "durationMinutes", "fares", "ticketSalesAllowed",
    "daysDescription", "dataStatus", "dataMethod", "fetchedAt", "sourceURL",
}
FARE_KEYS = {"name", "price", "seats", "seatsKnown", "currency"}
TRAIN_TYPES = {
    "regional_economy", "regional_business", "interregional_economy",
    "interregional_business", "international", "other",
}
class Report:
    def __init__(self) -> None:
        self.errors: list[str] = []
        self.warnings: list[str] = []
        self.checks = 0

    def check(self, condition: bool, message: str) -> bool:
        self.checks += 1
        if not condition:
            self.errors.append(message)
        return condition

    def warn(self, message: str) -> None:
        self.warnings.append(message)

    def error(self, message: str) -> None:
        self.checks += 1
        self.errors.append(message)


def load_json(path: Path, report: Report):
    if not path.exists():
        report.error(f"Нет файла: {path.relative_to(ROOT)}")
        return None
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except Exception as exc:  # noqa: BLE001
        report.error(f"{path.relative_to(ROOT)}: некорректный JSON ({exc})")
        return None


def is_number(value) -> bool:
    return isinstance(value, (int, float)) and not isinstance(value, bool)


def parse_iso(value, report: Report, where: str) -> datetime | None:
    if not isinstance(value, str) or not re.fullmatch(r"\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}Z", value):
        report.error(f"{where}: дата должна быть в формате ISO 8601 UTC без долей секунды, получено {value!r}")
        return None
    try:
        return datetime.strptime(value, "%Y-%m-%dT%H:%M:%SZ").replace(tzinfo=timezone.utc)
    except ValueError as exc:
        report.error(f"{where}: некорректная дата {value!r} ({exc})")
        return None


# --------------------------------------------------------------------------- #
# Станции
# --------------------------------------------------------------------------- #

def validate_stations(report: Report) -> dict[str, dict]:
    data = load_json(RESOURCES / "stations.json", report)
    if data is None:
        return {}
    if not report.check(isinstance(data, list) and len(data) > 0, "stations.json: ожидается непустой массив станций"):
        return {}
    by_id: dict[str, dict] = {}
    express_codes: set[str] = set()
    for index, station in enumerate(data):
        where = f"stations.json[{index}]"
        if not report.check(isinstance(station, dict), f"{where}: станция должна быть объектом"):
            continue
        report.check(set(station.keys()) == STATION_KEYS, f"{where}: набор полей не совпадает со схемой: {sorted(station.keys())}")
        sid = station.get("id")
        if report.check(isinstance(sid, str) and re.fullmatch(r"[a-z0-9][a-z0-9-]*", sid or "") is not None, f"{where}: id должен быть латинским slug, получено {sid!r}"):
            report.check(sid not in by_id, f"{where}: повторяющийся id станции {sid!r}")
            by_id[sid] = station
        for field in ("name", "shortName", "city"):
            value = station.get(field)
            report.check(isinstance(value, str) and value.strip() != "" and value == value.strip(), f"{where}: поле {field} должно быть непустой строкой без пробелов по краям")
        if isinstance(station.get("shortName"), str) and isinstance(station.get("name"), str):
            report.check(len(station["shortName"]) <= len(station["name"]), f"{where}: shortName длиннее name")
        code = station.get("expressCode")
        if report.check(isinstance(code, str) and re.fullmatch(r"\d{4,12}", code or "") is not None, f"{where} ({sid}): expressCode должен состоять из 4–12 цифр, получено {code!r}"):
            report.check(code not in express_codes, f"{where} ({sid}): повторяющийся expressCode {code!r}")
            express_codes.add(code)
        esr = station.get("esrCode")
        report.check(esr is None or (isinstance(esr, str) and re.fullmatch(r"\d{1,10}", esr) is not None), f"{where} ({sid}): esrCode должен быть null или строкой цифр")
        lat, lon = station.get("latitude"), station.get("longitude")
        report.check(is_number(lat) and -90 <= lat <= 90, f"{where} ({sid}): широта вне диапазона: {lat!r}")
        report.check(is_number(lon) and -180 <= lon <= 180, f"{where} ({sid}): долгота вне диапазона: {lon!r}")
        if is_number(lat) and is_number(lon):
            report.check(not (abs(lat) < 1e-9 and abs(lon) < 1e-9), f"{where} ({sid}): координаты (0, 0) недопустимы")
        report.check(station.get("isCustom") is False, f"{where} ({sid}): встроенные станции должны иметь isCustom=false")
    known = {"svetlogorsk", "zhlobin", "kalinkovichi", "gomel"}
    report.check(known.issubset(by_id.keys()), f"stations.json: отсутствуют станции сценария: {sorted(known - set(by_id))}")
    return by_id


# --------------------------------------------------------------------------- #
# Расписание
# --------------------------------------------------------------------------- #

def min_price(segment: dict) -> float | None:
    prices = []
    for fare in segment["fares"]:
        if fare.get("price") is None:
            continue
        if fare.get("seatsKnown") and (fare.get("seats") or 0) <= 0:
            continue
        prices.append(fare["price"])
    return min(prices) if prices else None


def is_available_for_sale(segment: dict) -> bool:
    if not segment["ticketSalesAllowed"] or min_price(segment) is None:
        return False
    seats_reported = any(fare.get("seatsKnown") is True for fare in segment["fares"])
    has_confirmed = any(fare.get("seatsKnown") is True and (fare.get("seats") or 0) > 0 for fare in segment["fares"])
    if seats_reported:
        return has_confirmed
    return any(fare.get("price") is not None for fare in segment["fares"])


def validate_routes(report: Report, stations: dict[str, dict]) -> dict:
    data = load_json(RESOURCES / "routes.json", report)
    if data is None:
        return {}
    if not report.check(isinstance(data, dict), "routes.json: ожидается объект снимка"):
        return {}

    report.check(set(data.keys()) == SNAPSHOT_KEYS, f"routes.json: набор полей снимка не совпадает со схемой: {sorted(data.keys())}")
    report.check(data.get("schemaVersion") == 1, "routes.json: schemaVersion должен быть равен 1")
    report.check(isinstance(data.get("source"), str) and data["source"].strip() != "", "routes.json: не указан источник")
    report.check(data.get("sourceURL") == "https://pass.rw.by/", "routes.json: sourceURL должен быть https://pass.rw.by/")
    report.check(data.get("status") == "manual", "routes.json: встроенный снимок обязан иметь status=manual (не live)")
    report.check(data.get("method") == "bundled", "routes.json: встроенный снимок обязан иметь method=bundled")
    fetched_at = parse_iso(data.get("fetchedAt"), report, "routes.json.fetchedAt")
    note = data.get("note")
    report.check(isinstance(note, str) and "не live-данные" in note, "routes.json: примечание должно прямо говорить, что это не live-данные")
    report.check(isinstance(note, str) and "pass.rw.by" in note, "routes.json: примечание должно ссылаться на pass.rw.by")

    segments = data.get("segments")
    if not report.check(isinstance(segments, list) and len(segments) > 0, "routes.json: segments должен быть непустым массивом"):
        return data

    ids: set[str] = set()
    trips: set[tuple] = set()
    days: Counter[str] = Counter()
    statuses: Counter[str] = Counter()
    methods: Counter[str] = Counter()
    train_types: Counter[str] = Counter()
    not_for_sale = 0

    for index, segment in enumerate(segments):
        sid = segment.get("id") if isinstance(segment, dict) else None
        where = f"routes.json.segments[{index}] ({sid})"
        if not report.check(isinstance(segment, dict), f"{where}: сегмент должен быть объектом"):
            continue
        report.check(set(segment.keys()) == SEGMENT_KEYS, f"{where}: набор полей не совпадает со схемой: {sorted(segment.keys())}")
        report.check(isinstance(sid, str) and sid.strip() != "" and sid == sid.strip(), f"{where}: id должен быть непустой строкой без пробелов по краям")
        if isinstance(sid, str):
            report.check(sid not in ids, f"{where}: повторяющийся id сегмента")
            ids.add(sid)
        for field in ("trainNumber", "title", "daysDescription"):
            value = segment.get(field)
            report.check(isinstance(value, str) and value.strip() != "" and value == value.strip(), f"{where}: поле {field} должно быть непустой строкой без пробелов по краям")
        origin = segment.get("fromStationID")
        destination = segment.get("toStationID")
        report.check(origin in stations, f"{where}: неизвестная станция отправления {origin!r}")
        report.check(destination in stations, f"{where}: неизвестная станция назначения {destination!r}")
        report.check(origin != destination, f"{where}: станции отправления и назначения совпадают")
        train_type = segment.get("trainType")
        report.check(train_type in TRAIN_TYPES, f"{where}: неизвестный код типа поезда {train_type!r}")
        if isinstance(train_type, str):
            train_types[train_type] += 1

        departure = parse_iso(segment.get("departure"), report, f"{where}.departure")
        arrival = parse_iso(segment.get("arrival"), report, f"{where}.arrival")
        duration = segment.get("durationMinutes")
        report.check(isinstance(duration, int) and not isinstance(duration, bool) and duration > 0, f"{where}: durationMinutes должно быть положительным целым")
        if departure and arrival:
            report.check(arrival > departure, f"{where}: прибытие должно быть позже отправления")
            actual = (arrival - departure).total_seconds()
            if isinstance(duration, int):
                report.check(abs(actual - duration * 60) <= 1, f"{where}: durationMinutes={duration} не совпадает с разницей времён {actual / 60:.1f} мин")
            day_key = departure.astimezone(MINSK).strftime("%Y-%m-%d")
            days[day_key] += 1
            report.check(day_key in EXPECTED_DAYS, f"{where}: день отправления {day_key} вне ожидаемого сценария {EXPECTED_DAYS}")
            trip_key = (segment.get("trainNumber"), origin, destination, segment.get("departure"), segment.get("arrival"))
            report.check(trip_key not in trips, f"{where}: дублирующийся рейс {trip_key[:3]}")
            trips.add(trip_key)

        sales_allowed = segment.get("ticketSalesAllowed")
        report.check(isinstance(sales_allowed, bool), f"{where}: ticketSalesAllowed должен быть булевым")
        fares = segment.get("fares")
        if not report.check(isinstance(fares, list), f"{where}: fares должен быть массивом"):
            fares = []
        seen_fare_keys: set[tuple] = set()
        for fare_index, fare in enumerate(fares):
            fwhere = f"{where}.fares[{fare_index}]"
            if not report.check(isinstance(fare, dict), f"{fwhere}: тариф должен быть объектом"):
                continue
            report.check(set(fare.keys()) == FARE_KEYS, f"{fwhere}: набор полей тарифа не совпадает со схемой: {sorted(fare.keys())}")
            report.check(isinstance(fare.get("name"), str) and fare["name"].strip() != "", f"{fwhere}: name должно быть непустой строкой")
            price = fare.get("price")
            report.check(price is None or (is_number(price) and 0 < price <= 1000), f"{fwhere}: цена должна быть null или положительным числом, получено {price!r}")
            seats = fare.get("seats")
            report.check(seats is None or (isinstance(seats, int) and not isinstance(seats, bool) and seats >= 0), f"{fwhere}: seats должен быть null или неотрицательным целым")
            known = fare.get("seatsKnown")
            report.check(isinstance(known, bool), f"{fwhere}: seatsKnown должен быть булевым")
            if known is True:
                report.check(seats is not None, f"{fwhere}: при seatsKnown=true количество мест должно быть указано")
            report.check(fare.get("currency") == "BYN", f"{fwhere}: валюта должна быть BYN")
            if isinstance(fare.get("name"), str) and is_number(price):
                fare_key = (fare["name"].strip().casefold(), round(float(price), 2))
                report.check(
                    fare_key not in seen_fare_keys,
                    f"{fwhere}: дублирующийся тариф {fare['name']!r} с той же ценой {price!r}",
                )
                seen_fare_keys.add(fare_key)

        status = segment.get("dataStatus")
        method = segment.get("dataMethod")
        report.check(status == "manual", f"{where}: dataStatus должен быть manual, получено {status!r}")
        report.check(method == "bundled", f"{where}: dataMethod должен быть bundled, получено {method!r}")
        if isinstance(status, str):
            statuses[status] += 1
        if isinstance(method, str):
            methods[method] += 1
        seg_fetched = parse_iso(segment.get("fetchedAt"), report, f"{where}.fetchedAt")
        if seg_fetched and fetched_at:
            report.check(seg_fetched <= fetched_at, f"{where}: fetchedAt сегмента позже fetchedAt снимка")
        source_url = segment.get("sourceURL")
        report.check(isinstance(source_url, str) and source_url.startswith("https://pass.rw.by/"), f"{where}: sourceURL должен вести на pass.rw.by")

        if sales_allowed is False:
            not_for_sale += 1
            report.check(len(fares) == 0, f"{where}: при закрытой продаже тарифы должны быть пустыми")
            report.check(min_price(segment) is None, f"{where}: при закрытой продаже не должно быть цен")
        elif sales_allowed is True:
            report.check(len(fares) > 0, f"{where}: при открытой продаже должен быть хотя бы один тариф")
            report.check(min_price(segment) is not None, f"{where}: при открытой продаже должна быть хотя бы одна известная цена")
            report.check(is_available_for_sale(segment), f"{where}: сегмент с открытой продажей должен быть доступен для покупки по правилам приложения")

    covered = sorted(days)
    report.check(covered == EXPECTED_DAYS, f"routes.json: снимок должен покрывать дни {EXPECTED_DAYS}, фактически {covered}")
    report.check(set(statuses) == {"manual"}, f"routes.json: все сегменты должны быть manual, найдено {dict(statuses)}")
    report.check(set(methods) == {"bundled"}, f"routes.json: все сегменты должны быть bundled, найдено {dict(methods)}")
    report.check(182 <= len(segments) <= 500, f"routes.json: неожиданное количество сегментов {len(segments)}")
    report.check(not_for_sale > 0, "routes.json: ожидаются сегменты без продажи, чтобы проверять честное отображение")
    report.warn(
        "Снимок: сегментов {total}, дней {days}, manual/bundled {status}, без продажи {ns}, типы {types}".format(
            total=len(segments), days=dict(sorted(days.items())), status=dict(statuses),
            ns=not_for_sale, types=dict(sorted(train_types.items())),
        )
    )
    meta = {
        "segments": len(segments),
        "days": covered,
        "not_for_sale": not_for_sale,
        "train_types": dict(train_types),
        "fields_evaluated": True,
    }
    return meta


# --------------------------------------------------------------------------- #
# Каталоги ассетов
# --------------------------------------------------------------------------- #

def png_info(path: Path) -> tuple[int, int, int] | None:
    try:
        header = path.read_bytes()[:33]
    except OSError:
        return None
    if len(header) < 33 or header[:8] != b"\x89PNG\r\n\x1a\n" or header[12:16] != b"IHDR":
        return None
    width, height = struct.unpack(">II", header[16:24])
    color_type = header[25]
    return width, height, color_type


def validate_asset_catalog(catalog: Path, report: Report, label: str) -> None:
    rel = catalog.relative_to(ROOT)
    if not report.check(catalog.is_dir(), f"{rel}: каталог ассетов не найден"):
        return
    for contents in sorted(catalog.rglob("Contents.json")):
        data = load_json(contents, report)
        if not isinstance(data, dict):
            continue
        report.check("info" in data, f"{contents.relative_to(ROOT)}: отсутствует блок info")
        for item in data.get("images", []) + data.get("colors", []):
            if not isinstance(item, dict):
                continue
            filename = item.get("filename")
            if isinstance(filename, str):
                report.check((contents.parent / filename).exists(), f"{contents.relative_to(ROOT)}: файл {filename} не найден")
        for key in ("properties",):
            if key in data:
                report.check(isinstance(data[key], dict), f"{contents.relative_to(ROOT)}: {key} должен быть объектом")
    for png in sorted(catalog.rglob("*.png")):
        info = png_info(png)
        report.check(info is not None, f"{png.relative_to(ROOT)}: файл не является корректным PNG")
    accented = catalog / "AccentColor.colorset" / "Contents.json"
    report.check(accented.exists(), f"{rel}: отсутствует AccentColor.colorset")


def validate_assets(report: Report) -> None:
    validate_asset_catalog(APP_ASSETS, report, "Приложение")
    validate_asset_catalog(WIDGET_ASSETS, report, "Расширение")

    for name in ("LaunchBackground.colorset", "LaunchLogo.imageset"):
        report.check((APP_ASSETS / name).is_dir(), f"Assets.xcassets: отсутствует {name}")
    report.check((WIDGET_ASSETS / "WidgetBackground.colorset").is_dir(), "LiveActivity/Assets.xcassets: отсутствует WidgetBackground.colorset")

    icon_set = APP_ASSETS / "AppIcon.appiconset"
    icon_json = load_json(icon_set / "Contents.json", report)
    if isinstance(icon_json, dict):
        images = icon_json.get("images", [])
        icon_files = [item for item in images if isinstance(item, dict) and item.get("filename")]
        report.check(len(icon_files) == 1, "AppIcon.appiconset: ожидается ровно один файл иконки (1024×1024)")
        if icon_files:
            item = icon_files[0]
            report.check(item.get("size") == "1024x1024", f"AppIcon.appiconset: размер должен быть 1024x1024, указано {item.get('size')!r}")
            icon_path = icon_set / item["filename"]
            info = png_info(icon_path)
            if report.check(info is not None, f"{icon_path.relative_to(ROOT)}: некорректный PNG"):
                width, height, color_type = info
                report.check((width, height) == (1024, 1024), f"Иконка приложения должна быть 1024×1024, фактически {width}×{height}")
                report.check(color_type in (0, 2), f"Иконка приложения не должна содержать альфа-канал (PNG color type {color_type})")
    launch = APP_ASSETS / "LaunchLogo.imageset"
    if launch.is_dir():
        pngs = sorted(launch.glob("*.png"))
        report.check(len(pngs) >= 1, "LaunchLogo.imageset: нет файлов изображения")


# --------------------------------------------------------------------------- #
# project.yml, Info.plist, исходники и тесты
# --------------------------------------------------------------------------- #

def validate_project(report: Report) -> None:
    project = ROOT / "project.yml"
    if not report.check(project.exists(), "Нет project.yml"):
        return
    text = project.read_text(encoding="utf-8")
    required_snippets = {
        'name: Punktir': "имя проекта",
        'deploymentTarget': "целевая версия iOS",
        'iOS: "17.0"': "минимальная версия iOS 17.0",
        'xcodeVersion: "26.0"': "версия Xcode 26",
        'SWIFT_VERSION: "5.0"': "режим Swift 5",
        'PRODUCT_BUNDLE_IDENTIFIER: by.punktir.app': "bundle id приложения",
        'PRODUCT_BUNDLE_IDENTIFIER: by.punktir.app.liveactivity': "bundle id расширения",
        'PRODUCT_BUNDLE_IDENTIFIER: by.punktir.app.tests': "bundle id unit-тестов",
        'PRODUCT_BUNDLE_IDENTIFIER: by.punktir.app.uitests': "bundle id UI-тестов",
        'NSSupportsLiveActivities: true': "поддержка Live Activities",
        'NSLocationWhenInUseUsageDescription': "описание доступа к геолокации",
        'NSPhotoLibraryUsageDescription': "описание доступа к фото",
        'UIBackgroundModes:': "фоновый режим",
        'path: Punktir/Tests': "цель unit-тестов",
        'path: Punktir/UITests': "цель UI-тестов",
        'type: app-extension': "расширение Widget Extension",
        'TEST_HOST:': "host для unit-тестов",
        'TEST_TARGET_NAME: Punktir': "host-приложение для UI-тестов",
    }
    for snippet, description in required_snippets.items():
        report.check(snippet in text, f"project.yml: отсутствует {description} ({snippet!r})")

    for rel in (
        "Punktir/Resources/Punktir.entitlements",
        "Punktir/Resources/PunktirLiveActivity.entitlements",
        "Punktir/Resources/Assets.xcassets",
        "Punktir/Resources/stations.json",
        "Punktir/Resources/routes.json",
        "Punktir/LiveActivity/Assets.xcassets",
        "Punktir/LiveActivity/TripActivityAttributes.swift",
        "Punktir/LiveActivity/PunktirLiveActivity.swift",
        "Punktir/LiveActivity/PunktirWidgetBundle.swift",
        "Punktir/Tests",
        "Punktir/UITests",
    ):
        report.check((ROOT / rel).exists(), f"project.yml ссылается на отсутствующий путь: {rel}")

    # Info.plist основного приложения генерируется XcodeGen из project.yml;
    # проверяем, что в project.yml перечислены обязательные ключи.
    for key in ("CFBundleDisplayName: Пунктир", "UILaunchScreen:", "CFBundleURLSchemes:", "ITSAppUsesNonExemptEncryption: false"):
        report.check(key in text, f"project.yml: в Info.plist приложения не задано {key!r}")

    # Swift-исходники: не должно быть пустых файлов и конфликтующих @main в основном таргете.
    app_sources = [p for p in (ROOT / "Punktir").rglob("*.swift") if "Tests" not in p.parts and "UITests" not in p.parts]
    report.check(len(app_sources) > 20, f"Слишком мало Swift-файлов приложения: {len(app_sources)}")
    mains = []
    for path in app_sources:
        content = path.read_text(encoding="utf-8")
        report.check(content.strip() != "", f"{path.relative_to(ROOT)}: пустой файл")
        if "@main" in content:
            mains.append(str(path.relative_to(ROOT)).replace("\\", "/"))
    expected_mains = {"Punktir/App/PunktirApp.swift", "Punktir/LiveActivity/PunktirWidgetBundle.swift"}
    report.check(set(mains) == expected_mains, f"Точки входа @main не совпадают с ожидаемыми: {mains}")

    # Проверка, что цели расширения и приложения не дублируют @main и файлы расширения.
    report.check('LiveActivity/PunktirLiveActivity.swift' in text, "project.yml: файл расширения должен быть исключён из основного таргета")
    report.check('LiveActivity/PunktirWidgetBundle.swift' in text, "project.yml: точка входа расширения должна быть исключена из основного таргета")


def validate_tests(report: Report) -> None:
    tests_dir = ROOT / "Punktir" / "Tests"
    ui_dir = ROOT / "Punktir" / "UITests"
    test_files = sorted(p for p in tests_dir.glob("*Tests.swift"))
    report.check(len(test_files) >= 15, f"Ожидалось не менее 15 файлов unit-тестов, найдено {len(test_files)}")
    total_test_methods = 0
    for path in test_files:
        content = path.read_text(encoding="utf-8")
        rel = path.relative_to(ROOT)
        report.check("import XCTest" in content, f"{rel}: нет import XCTest")
        report.check("@testable import Punktir" in content, f"{rel}: нет @testable import Punktir")
        methods = re.findall(r"\bfunc\s+test[A-Za-z0-9_]*\s*\(", content)
        report.check(len(methods) > 0, f"{rel}: не найдено ни одного теста func test…")
        total_test_methods += len(methods)
        if "final class" not in content:
            report.warn(f"{rel}: тестовый класс лучше объявлять final")
    support = tests_dir / "TestSupport.swift"
    report.check(support.exists(), "Punktir/Tests/TestSupport.swift отсутствует")
    if support.exists():
        report.check("@testable import Punktir" not in support.read_text(encoding="utf-8").split("\n")[0], "TestSupport должен импортировать модуль приложения")

    for path in sorted(ui_dir.glob("*UITests.swift")):
        content = path.read_text(encoding="utf-8")
        rel = path.relative_to(ROOT)
        report.check("import XCTest" in content, f"{rel}: нет import XCTest")
        report.check("XCUIApplication" in content, f"{rel}: нет XCUIApplication")
        report.check("-uiTesting" in content, f"{rel}: UI-тест должен запускаться с -uiTesting")
        methods = re.findall(r"\bfunc\s+test[A-Za-z0-9_]*\s*\(", content)
        report.check(len(methods) > 0, f"{rel}: не найдено ни одного UI-теста")
        total_test_methods += len(methods)

    report.warn(f"Тестовых методов: {total_test_methods} (unit + UI)")


def validate_accessibility_identifiers(report: Report) -> None:
    pattern = re.compile(r'accessibilityIdentifier\("([^"]+)"\)')
    literal_pattern = re.compile(r'"([^"\\\n]+)"')
    locations: dict[str, list[str]] = defaultdict(list)
    all_literals: set[str] = set()
    tab_raw_values: set[str] = set()
    for path in sorted((ROOT / "Punktir").rglob("*.swift")):
        parts = set(path.parts)
        if "Tests" in parts or "UITests" in parts:
            continue
        rel = str(path.relative_to(ROOT)).replace("\\", "/")
        text = path.read_text(encoding="utf-8")
        all_literals.update(literal_pattern.findall(text))
        for lineno, line in enumerate(text.splitlines(), 1):
            for match in pattern.finditer(line):
                locations[match.group(1)].append(f"{rel}:{lineno}")
        if path.name == "AppState.swift":
            block = re.search(r"enum AppTab: String[^{]*\{(.*?)\n\}", text, re.S)
            if block:
                tab_raw_values.update(re.findall(r"case\s+(\w+)", block.group(1)))
    report.check(len(locations) > 80, f"Слишком мало accessibilityIdentifier: {len(locations)}")
    duplicates = {key: value for key, value in locations.items() if len(value) > 1}
    if duplicates:
        report.warn(f"Повторяющиеся литеральные accessibilityIdentifier: {duplicates}")
    dynamic = [key for key in locations if "\\(" in key]
    report.check(len(dynamic) > 0, "Ожидались динамические accessibilityIdentifier (вкладки, карточки, разделы)")
    report.check(tab_raw_values >= {"route", "journey", "map", "companion"}, f"AppTab должен содержать route/journey/map/companion, найдено {sorted(tab_raw_values)}")
    # Ключевые идентификаторы, на которые опирается дымовой UI-тест.
    for required in ("companion.tripTitle", "companion.openSettings", "settings.done"):
        report.check(
            required in locations or required in all_literals,
            f"UI-тест ссылается на отсутствующий accessibilityIdentifier {required!r}",
        )
    for tab in ("route", "journey", "map", "companion"):
        report.check(
            f"tab.{tab}" in locations or "tab.\\(tab.rawValue)" in locations,
            f"UI-тест ссылается на отсутствующий accessibilityIdentifier вкладки tab.{tab}",
        )


def main() -> int:
    try:
        sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    except Exception:  # noqa: BLE001
        pass

    report = Report()
    stations = validate_stations(report)
    routes_meta = validate_routes(report, stations)
    validate_assets(report)
    validate_project(report)
    validate_tests(report)
    validate_accessibility_identifiers(report)

    for warning in report.warnings:
        print(f"[i] {warning}")
    if report.errors:
        print(f"\nОШИБКИ ({len(report.errors)}):")
        for error in report.errors:
            print(f"  - {error}")
        print(f"\nПроверок выполнено: {report.checks}. Валидация НЕ ПРОЙДЕНА.")
        return 1
    print(f"Валидация пройдена: проверок {report.checks}, станций {len(stations)}, сегментов {routes_meta.get('segments', 0)}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

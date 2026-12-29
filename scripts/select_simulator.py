#!/usr/bin/env python3
"""Печатает UDID доступного iPhone-симулятора для xcodebuild test.

Запускается на macOS-раннере GitHub Actions (и локально на Mac). Выбирает
самый новый runtime iOS среди доступных iPhone-устройств. Если симуляторов нет,
завершается с кодом 1 и понятным сообщением.
"""
from __future__ import annotations

import json
import argparse
import subprocess
import sys


def runtime_sort_key(runtime: str) -> tuple:
    # Имя runtime выглядит как com.apple.CoreSimulator.SimRuntime.iOS-26-2.
    # Разбираем числа, чтобы iOS-26-10 считался новее iOS-26-2.
    tail = runtime.rsplit(".", 1)[-1]
    parts = tail.replace("iOS-", "").split("-")
    numbers = []
    for part in parts:
        try:
            numbers.append(int(part))
        except ValueError:
            numbers.append(0)
    return tuple(numbers) + (runtime,)


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--device", help="Exact iPhone model to reuse or create, e.g. iPhone 13")
    args = parser.parse_args()
    try:
        raw = subprocess.check_output(
            ["xcrun", "simctl", "list", "devices", "available", "--json"],
            text=True,
        )
    except Exception as exc:  # noqa: BLE001
        print(f"Не удалось получить список симуляторов через xcrun simctl: {exc}", file=sys.stderr)
        return 1

    try:
        devices = json.loads(raw).get("devices", {})
    except json.JSONDecodeError as exc:
        print(f"Некорректный JSON от simctl: {exc}", file=sys.stderr)
        return 1

    candidates: list[tuple[tuple, str, str, str]] = []
    for runtime, items in devices.items():
        if "iOS" not in runtime:
            continue
        if not isinstance(items, list):
            continue
        for device in items:
            if not isinstance(device, dict):
                continue
            name = str(device.get("name", ""))
            udid = device.get("udid")
            if device.get("isAvailable") is True and name.startswith("iPhone") and isinstance(udid, str) and udid:
                candidates.append((runtime_sort_key(runtime), runtime, name, udid))

    if not candidates:
        print("Нет доступного iPhone-симулятора с runtime iOS.", file=sys.stderr)
        print("Доступные runtime: " + ", ".join(sorted(devices.keys())), file=sys.stderr)
        return 1

    candidates.sort(key=lambda item: (item[0], item[2]))
    if args.device:
        matching = [item for item in candidates if item[2] == args.device]
        if matching:
            candidates = matching
        else:
            try:
                types = json.loads(subprocess.check_output(
                    ["xcrun", "simctl", "list", "devicetypes", "--json"], text=True
                )).get("devicetypes", [])
                device_type = next(t["identifier"] for t in types if t.get("name") == args.device)
                runtime = candidates[-1][1]
                created = subprocess.check_output(
                    ["xcrun", "simctl", "create", args.device, device_type, runtime], text=True
                ).strip()
                print(f"Создан симулятор: {args.device} ({runtime})", file=sys.stderr)
                print(created)
                return 0
            except Exception as exc:
                print(f"Не удалось подготовить {args.device}: {exc}", file=sys.stderr)
                return 1
    _, runtime, name, udid = candidates[-1]
    print(f"Выбран симулятор: {name} ({runtime})", file=sys.stderr)
    print(udid)
    return 0


if __name__ == "__main__":
    sys.exit(main())

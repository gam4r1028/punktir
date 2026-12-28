#!/usr/bin/env python3
"""Подставляет профили подписи в сгенерированный XcodeGen проект.

project.yml задаёт для целей приложения и расширения:
    PROVISIONING_PROFILE_SPECIFIER: "$(PUNKTIR_APP_PROFILE)"
    PROVISIONING_PROFILE_SPECIFIER: "$(PUNKTIR_WIDGET_PROFILE)"
Сам XcodeGen не знает о секретах CI, поэтому перед архивацией скрипт заменяет
эти ссылки на конкретные значения:
  * App Store Connect (автоматическая подпись) — пустая строка, профиль
    подбирается Xcode через -allowProvisioningUpdates;
  * ручная подпись — UUID установленных профилей .mobileprovision.

Скрипт не печатает содержимое профилей и не изменяет ничего, кроме
project.pbxproj. Если ссылка-заполнитель не найдена, завершается с ошибкой,
чтобы подпись не собралась молча с чужими настройками.
"""
from __future__ import annotations

import argparse
import re
import sys
from pathlib import Path

PLACEHOLDERS = {
    "app": re.compile(r"\$[\(\{]PUNKTIR_APP_PROFILE[\)\}]"),
    "widget": re.compile(r"\$[\(\{]PUNKTIR_WIDGET_PROFILE[\)\}]"),
}


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", required=True, help="Путь к Punktir.xcodeproj/project.pbxproj")
    parser.add_argument("--app-profile", required=True, help="UUID профиля приложения или пустая строка")
    parser.add_argument("--widget-profile", required=True, help="UUID профиля расширения или пустая строка")
    args = parser.parse_args()

    path = Path(args.project)
    if not path.is_file():
        print(f"Ошибка: файл проекта не найден: {path}", file=sys.stderr)
        return 1

    uuid_pattern = re.compile(r"^[0-9A-Fa-f-]{36}$")
    # Пустое значение допустимо для обоих профилей: это режим автоматической
    # подписи App Store Connect, где профиль подбирает Xcode.
    for label, value in (
        ("app-profile", args.app_profile),
        ("widget-profile", args.widget_profile),
    ):
        if value == "":
            continue
        if not uuid_pattern.fullmatch(value):
            print(f"Ошибка: {label} должен быть UUID профиля, получено {value!r}.", file=sys.stderr)
            return 1

    text = path.read_text(encoding="utf-8")

    replacements = {
        "app": args.app_profile,
        "widget": args.widget_profile,
    }
    counts = {}
    for key, regex in PLACEHOLDERS.items():
        text, count = regex.subn(lambda _match, value=replacements[key]: value, text)
        counts[key] = count
        if count == 0:
            print(
                f"Ошибка: в {path} не найдена ссылка для {key}-профиля. "
                "Проверьте, что project.yml всё ещё использует PUNKTIR_APP_PROFILE/PUNKTIR_WIDGET_PROFILE "
                "и что проект пересоздан через xcodegen generate.",
                file=sys.stderr,
            )
            return 1

    path.write_text(text, encoding="utf-8")
    # Никаких значений профилей в лог не выводим — только количество замен.
    print(f"Настройки подписи применены: app-ссылок заменено {counts['app']}, widget-ссылок заменено {counts['widget']}.")
    return 0


if __name__ == "__main__":
    sys.exit(main())

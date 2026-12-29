# Резервная сборка IPA без тестов

Workflow: `.github/workflows/build-raw-ipa.yml`.
Он запускается только вручную, не зависит от основной сборки и не отменяет её.
Unit-, UI- и DOM-тесты пропущены; ошибки компиляции всё равно остановят сборку.
Собирается Release IPA с расширением Live Activity, без подписи, для SideStore.

1. Сначала слей PR с новой версией в `main`: GitHub показывает кнопку ручного
   запуска, когда файл workflow присутствует в основной ветке репозитория.
2. Открой GitHub → Actions → **Build raw IPA (manual, no tests)**.
3. Нажми **Run workflow**, выбери нужную ветку и runner `macos-26-intel`.
   Если этот runner недоступен, можно выбрать `macos-26`.
4. После успешной сборки скачай артефакт **Punktir-raw-unsigned-ipa**.
5. Распакуй ZIP и установи `Punktir-raw-unsigned.ipa` через SideStore.

Создание этого файла не запускает сборку. Секреты подписи не нужны.

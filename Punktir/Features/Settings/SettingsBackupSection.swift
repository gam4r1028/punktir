import SwiftUI
import UniformTypeIdentifiers

/// Резервное копирование, импорт и полный сброс. Экспорт — обычный JSON без
/// фотографий дневника (в нём только имена файлов), о чём интерфейс честно
/// предупреждает до импорта и после экспорта.
struct BackupSettingsSection: View {
    let onImport: (URL) -> Void
    let onResetAll: () -> Void

    @EnvironmentObject private var appState: AppState

    @State private var exportURL: URL?
    @State private var exportError: String?
    @State private var importerMessage: String?
    @State private var showImporter = false

    var body: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(
                    title: "Данные и резервная копия",
                    subtitle: "Локальное хранение, экспорт и импорт JSON",
                    icon: "externaldrive.fill"
                )

                Text("Все поездки, настройки, снимок расписания, история обновлений и пользовательские станции хранятся в одном JSON-файле в папке приложения. Экспорт создаёт переносимую копию этого файла; импорт полностью заменяет текущие данные, а не объединяет их.")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button {
                    prepareBackup()
                } label: {
                    Label(exportURL == nil ? "Подготовить резервную копию" : "Подготовить копию заново", systemImage: "doc.badge.plus")
                        .frame(maxWidth: .infinity)
                }
                .secondaryAction()
                .accessibilityIdentifier("settings.prepareBackup")

                if let exportURL {
                    ShareLink(item: exportURL) {
                        HStack(spacing: 8) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.subheadline.weight(.bold))
                            VStack(alignment: .leading, spacing: 1) {
                                Text("Поделиться файлом копии")
                                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                                Text(exportURL.lastPathComponent)
                                    .font(.caption2)
                                    .opacity(0.85)
                                    .lineLimit(1)
                            }
                            Spacer(minLength: 0)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .frame(maxWidth: .infinity)
                        .background(Theme.accentGradient, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("settings.shareBackup")
                    Text("Файл содержит состояние на момент подготовки. Если после этого вы изменили данные, подготовьте копию заново.")
                        .font(.caption2)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let exportError {
                    NoticeBanner(text: exportError, icon: "exclamationmark.triangle.fill", tint: Theme.danger)
                }

                NoticeBanner(
                    text: "Фотографии дневника не входят в резервную копию: в JSON сохраняются только имена файлов. На этом же устройстве после импорта снимки обычно остаются на месте, но на другом устройстве или после полного сброса они не восстановятся — переносите фотографии отдельно.",
                    icon: "photo.badge.exclamationmark",
                    tint: Theme.warning
                )

                Button {
                    showImporter = true
                } label: {
                    Label("Импортировать из файла", systemImage: "square.and.arrow.down.fill")
                        .frame(maxWidth: .infinity)
                }
                .secondaryAction()
                .accessibilityIdentifier("settings.importBackup")

                if let importerMessage {
                    NoticeBanner(text: importerMessage, icon: "exclamationmark.triangle.fill", tint: Theme.warning)
                }

                HairlineDivider()

                Text("Полный сброс")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.danger)
                Text("Удаляет все поездки, расходы, подарки, сборы, дневник с фотографиями, пользовательские станции, настройки, кэш расписания и запланированные уведомления. Приложение вернётся к приветственному экрану.")
                    .font(.caption)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                Button(role: .destructive) {
                    onResetAll()
                } label: {
                    Label("Удалить все данные", systemImage: "trash.fill")
                        .frame(maxWidth: .infinity)
                }
                .secondaryAction()
                .accessibilityIdentifier("settings.resetAll")
            }
        }
        .fileImporter(
            isPresented: $showImporter,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                if let url = urls.first {
                    importerMessage = nil
                    onImport(url)
                } else {
                    importerMessage = "Файл не выбран."
                }
            case .failure(let error):
                importerMessage = "Не удалось открыть файл: \(error.localizedDescription)"
            }
        }
    }

    private func prepareBackup() {
        exportError = nil
        do {
            exportURL = try appState.writeBackupFile()
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
        } catch {
            exportURL = nil
            exportError = "Не удалось подготовить резервную копию: \(error.localizedDescription)"
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
        }
    }
}

/// Сведения о приложении, версия сборки и честное описание ограничений.
struct AboutSettingsSection: View {
    private var version: String {
        (Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String) ?? "1.0.0"
    }

    private var build: String {
        (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "1"
    }

    var body: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "О приложении", subtitle: "«Пунктир» — нативный компаньон для поездок", icon: "info.circle.fill")

                VStack(spacing: 8) {
                    DetailRow(title: "Версия", value: "\(version) (\(build))", icon: "app.badge.fill")
                    DetailRow(title: "Платформа", value: "iOS 17 и новее, iPhone", icon: "iphone")
                    DetailRow(title: "Хранение данных", value: "Локально на устройстве", icon: "lock.shield.fill")
                }

                Text("«Пунктир» помогает спланировать поездку на поезде по Беларуси: найти варианты «туда и обратно», подтвердить покупку билетов, следить за этапом поездки, смотреть карту города, вести бюджет, список подарков, сборы и дневник. Четыре вкладки работают с общим состоянием, а интерфейс следует светлой и тёмной теме, Dynamic Type, «Уменьшению движения» и «Уменьшению прозрачности».")
                    .font(.footnote)
                    .foregroundStyle(Theme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)

                NoticeBanner(
                    text: "Приложение не является официальным сервисом БЖД и не покупает билеты. Расписание, цены и наличие мест перед покупкой проверяйте на pass.rw.by. Встроенный снимок расписания — ручной, а не live; кэш всегда помечается как кэш. Рейтинги, часы работы и фото мест не выдумываются: они показываются только если их вернул MapKit. GPS-координаты не подставляются без реального сигнала.",
                    icon: "checkmark.seal.fill",
                    tint: Theme.accent
                )

                Text("Сетевые запросы используются только для загрузки страниц pass.rw.by во встроенном WKWebView (по вашему запросу или по таймеру, пока приложение запущено), для поиска мест и пеших маршрутов через MapKit и для перехода во внешний навигатор. Личные данные, расходы, подарки и дневник никуда не отправляются.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityIdentifier("settings.about")
    }
}

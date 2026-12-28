import SwiftUI

struct StationEditorTarget: Identifiable {
    let id = UUID()
    let station: Station?
}

/// Создание и редактирование пользовательской станции. Черновик проверяется
/// через `StationDraft.validate()`: обязательны название, экспресс-код из
/// 4–12 цифр и корректные координаты. Куда сохранить — решает AppState.
struct StationEditorSheet: View {
    let station: Station?

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var draft: StationDraft
    @State private var errorMessage: String?

    init(station: Station?) {
        self.station = station
        _draft = State(initialValue: station.map { StationDraft(station: $0) } ?? StationDraft())
    }

    private var isEditing: Bool { station != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    NoticeBanner(
                        text: "Пользовательская станция хранится только на этом устройстве. Название, код и координаты вы указываете сами — приложение не проверяет станцию на сайте БЖД. Экспресс-код используется в запросах к pass.rw.by, поэтому указывайте только реальный код со станции или билета.",
                        icon: "info.circle.fill",
                        tint: Theme.accent
                    )

                    CardShell(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Название", subtitle: "Как станция будет отображаться в поездках и списках", icon: "textformat")
                            AppTextField(title: "Полное название *", placeholder: "Например, Станция Минск-Пассажирский", text: $draft.name, icon: "tram.fill")
                                .accessibilityIdentifier("stationEditor.name")
                            AppTextField(title: "Короткое название", placeholder: "Необязательно: для компактных карточек", text: $draft.shortName, icon: "textformat.size.smaller")
                                .accessibilityIdentifier("stationEditor.shortName")
                            AppTextField(title: "Город", placeholder: "Необязательно: например, Минск", text: $draft.city, icon: "building.2.fill")
                                .accessibilityIdentifier("stationEditor.city")
                        }
                    }

                    CardShell(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Коды станции", subtitle: "Нужны для запросов расписания", icon: "number")
                            AppTextField(title: "Экспресс-код * (4–12 цифр)", placeholder: "Например, 2100100", text: $draft.expressCode, keyboard: .numberPad, icon: "number")
                                .accessibilityIdentifier("stationEditor.expressCode")
                            AppTextField(title: "Код ESR", placeholder: "Необязательно", text: $draft.esrCode, keyboard: .numberPad, icon: "barcode")
                                .accessibilityIdentifier("stationEditor.esrCode")
                            Text("Экспресс-код — код станции на pass.rw.by. Если его нет, станцию можно сохранить, но онлайн-расписание для неё не загрузится. Код ESR необязателен.")
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    CardShell(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Координаты", subtitle: "Нужны для карты, плана прогулки и расстояния до вокзала", icon: "mappin.and.ellipse")
                            AppTextField(title: "Широта * (от −90 до 90)", placeholder: "Например, 53.8906", text: $draft.latitudeText, keyboard: .numbersAndPunctuation, icon: "arrow.up.and.down")
                                .accessibilityIdentifier("stationEditor.latitude")
                            AppTextField(title: "Долгота * (от −180 до 180)", placeholder: "Например, 27.5562", text: $draft.longitudeText, keyboard: .numbersAndPunctuation, icon: "arrow.left.and.right")
                                .accessibilityIdentifier("stationEditor.longitude")
                            Text("Указывайте десятичные градусы: широта и долгота из карт или справочника. Дробная часть отделяется точкой или запятой. Нулевые координаты (0, 0) не запрещены формой, но на карте такая станция окажется в Атлантическом океане — проверьте значения.")
                                .font(.caption)
                                .foregroundStyle(Theme.textTertiary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }

                    if let errorMessage {
                        NoticeBanner(text: errorMessage, icon: "exclamationmark.triangle.fill", tint: Theme.danger)
                            .accessibilityIdentifier("stationEditor.error")
                    }

                    Button {
                        save()
                    } label: {
                        Label(isEditing ? "Сохранить изменения" : "Добавить станцию", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .accessibilityIdentifier("stationEditor.save")
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle(isEditing ? "Моя станция" : "Новая станция")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("stationEditor.cancel")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func save() {
        switch draft.validate() {
        case .failure(let error):
            errorMessage = error.errorDescription ?? "Проверьте правильность заполнения полей."
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
        case .success:
            errorMessage = nil
            let result: Result<Station, StationValidationError>
            if let station {
                result = appState.updateCustomStation(id: station.id, from: draft)
            } else {
                result = appState.addCustomStation(from: draft)
            }
            switch result {
            case .success:
                Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
                dismiss()
            case .failure(let error):
                errorMessage = error.errorDescription ?? "Не удалось сохранить станцию."
                Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
            }
        }
    }
}

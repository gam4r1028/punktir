import SwiftUI

/// Быстрое сохранение места: в избранное (доступно без сети) и/или в план
/// прогулки с необязательной заметкой. Заметка применяется только к новой
/// остановке плана, чтобы случайно не перезаписать прежний текст.
struct SavePlaceSheet: View {
    let place: Place
    let tripID: UUID

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var addToFavorites = true
    @State private var addToWalk = false
    @State private var note = ""
    @State private var validationMessage: String?

    private var alreadyFavorite: Bool {
        appState.isFavoritePlace(tripID: tripID, placeID: place.id)
    }

    private var alreadyInWalk: Bool {
        appState.trip(id: tripID)?.walkPlan.contains(where: { $0.placeID == place.id }) ?? false
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    placeHeader

                    CardShell(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                            SectionHeader(title: "Куда сохранить", icon: "bookmark.fill")

                            ToggleRow(
                                title: alreadyFavorite ? "Уже в избранном" : "В избранное",
                                subtitle: "Место сохранится в поездке и будет доступно без интернета и поиска.",
                                icon: "star.fill",
                                isOn: Binding(
                                    get: { addToFavorites || alreadyFavorite },
                                    set: { addToFavorites = $0 }
                                )
                            )
                            .disabled(alreadyFavorite)
                            .accessibilityIdentifier("savePlace.favorite")

                            HairlineDivider()

                            ToggleRow(
                                title: alreadyInWalk ? "Уже в плане прогулки" : "В план прогулки",
                                subtitle: "Остановка появится в списке прогулки и на карте города.",
                                icon: "figure.walk",
                                isOn: Binding(
                                    get: { addToWalk && !alreadyInWalk },
                                    set: { addToWalk = $0 }
                                )
                            )
                            .disabled(alreadyInWalk)
                            .accessibilityIdentifier("savePlace.walk")

                            if addToWalk && !alreadyInWalk {
                                AppTextField(
                                    title: "Заметка к остановке",
                                    placeholder: "Например, купить магниты и открытки",
                                    text: $note,
                                    icon: "note.text"
                                )
                                .accessibilityIdentifier("savePlace.note")
                            }
                        }
                    }

                    if let validationMessage {
                        NoticeBanner(text: validationMessage, icon: "exclamationmark.triangle.fill", tint: Theme.warning)
                    }

                    Text("Заметка сохранится вместе с остановкой плана прогулки. Позже её можно изменить в плане прогулки, а избранное — убрать из карточки места.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 24)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle("Сохранить место")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("savePlace.cancel")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Сохранить") { save() }
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("savePlace.confirm")
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private var placeHeader: some View {
        CardShell(padding: 16) {
            HStack(alignment: .top, spacing: 12) {
                IconBadge(systemName: place.category.icon, tint: place.category.tint, size: 46)
                VStack(alignment: .leading, spacing: 3) {
                    Text(place.name)
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(place.address)
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(place.category.singularTitle)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(place.category.tint)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func save() {
        let shouldFavorite = addToFavorites && !alreadyFavorite
        let shouldWalk = addToWalk && !alreadyInWalk
        guard shouldFavorite || shouldWalk else {
            if alreadyFavorite || alreadyInWalk {
                validationMessage = "Это место уже сохранено выбранным способом. Отметьте другой вариант или закройте окно."
            } else {
                validationMessage = "Выберите хотя бы один способ сохранения: в избранное или в план прогулки."
            }
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .warning)
            return
        }
        validationMessage = nil

        if shouldFavorite {
            appState.toggleFavoritePlace(tripID: tripID, place: place)
        }
        if shouldWalk {
            let added = appState.addPlaceToWalkPlan(tripID: tripID, place: place)
            if added {
                let trimmed = note.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty,
                   let stop = appState.trip(id: tripID)?.walkPlan.first(where: { $0.placeID == place.id }) {
                    appState.updateWalkStopNote(tripID: tripID, stopID: stop.id, note: trimmed)
                }
            }
        }
        Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
        dismiss()
    }
}

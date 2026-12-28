import SwiftUI
import Photos
import PhotosUI
import UIKit

struct DiaryEditorTarget: Identifiable {
    let id = UUID()
    let tripID: UUID
    let entry: DiaryEntry?
}

struct NewDiaryPhoto: Identifiable {
    let id = UUID()
    let data: Data
    let image: UIImage
}

/// Создание и редактирование записи дневника. Фотографии выбираются через
/// PhotosPicker, показываются превью, а сохраняются в локальную папку поездки
/// только после нажатия «Сохранить». Существующие фото можно убрать из записи.
struct DiaryEditorSheet: View {
    let tripID: UUID
    let entry: DiaryEntry?

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var title: String
    @State private var text: String
    @State private var placeName: String
    @State private var mood: DiaryMood
    @State private var date: Date
    @State private var keptPhotoNames: [String]
    @State private var newPhotos: [NewDiaryPhoto] = []
    @State private var photoPickerItem: PhotosPickerItem?
    @State private var isLoadingPhoto = false
    @State private var photoError: String?
    @State private var validationMessage: String?

    init(tripID: UUID, entry: DiaryEntry?) {
        self.tripID = tripID
        self.entry = entry
        _title = State(initialValue: entry?.title ?? "")
        _text = State(initialValue: entry?.text ?? "")
        _placeName = State(initialValue: entry?.placeName ?? "")
        _mood = State(initialValue: entry?.mood ?? .calm)
        _date = State(initialValue: entry?.date ?? Date())
        _keptPhotoNames = State(initialValue: entry?.photoFileNames ?? [])
    }

    private var isEditing: Bool { entry != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    basicsCard
                    moodCard
                    textCard
                    photosCard

                    if let validationMessage {
                        NoticeBanner(text: validationMessage, icon: "exclamationmark.triangle.fill", tint: Theme.warning)
                    }

                    Button {
                        save()
                    } label: {
                        Label(isEditing ? "Сохранить запись" : "Добавить запись", systemImage: "checkmark.circle.fill")
                            .frame(maxWidth: .infinity)
                    }
                    .prominentAction()
                    .accessibilityIdentifier("diaryEditor.save")

                    Text("Запись и фотографии сохраняются только на этом устройстве. В экспортируемую резервную копию попадают имена файлов фотографий, но не сами изображения.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 28)
                .frame(maxWidth: 640)
                .frame(maxWidth: .infinity)
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle(isEditing ? "Запись дневника" : "Новая запись")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Отмена") { dismiss() }
                        .foregroundStyle(Theme.textSecondary)
                        .accessibilityIdentifier("diaryEditor.cancel")
                }
            }
            .onChange(of: photoPickerItem) { _, item in
                guard let item else { return }
                Task { await loadPhoto(item) }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Basics

    private var basicsCard: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeader(title: "О записи", subtitle: "Заголовок или текст обязателен — хотя бы что-то одно", icon: "book.fill")
                AppTextField(title: "Заголовок", placeholder: "Например, первый вечер в Гомеле", text: $title, icon: "textformat")
                    .accessibilityIdentifier("diaryEditor.title")
                AppTextField(title: "Место", placeholder: "Например, набережная или кафе", text: $placeName, icon: "mappin.and.ellipse")
                    .accessibilityIdentifier("diaryEditor.place")
                DatePicker("Дата записи", selection: $date, displayedComponents: [.date, .hourAndMinute])
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Theme.textPrimary)
                    .tint(Theme.accent)
                    .accessibilityIdentifier("diaryEditor.date")
            }
        }
    }

    private var moodCard: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Настроение", icon: "face.smiling.fill")
                FlowLayout(spacing: 8) {
                    ForEach(DiaryMood.allCases) { item in
                        FilterChip(title: item.title, icon: item.icon, isSelected: mood == item, tint: Theme.warning) {
                            mood = item
                            Haptics.selection(enabled: appState.settings.hapticsEnabled)
                        }
                        .accessibilityIdentifier("diaryEditor.mood.\(item.rawValue)")
                    }
                }
            }
        }
    }

    // MARK: - Text

    private var textCard: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Текст записи", icon: "text.alignleft")
                ZStack(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Что запомнилось: места, люди, впечатления…")
                            .font(.body)
                            .foregroundStyle(Theme.textTertiary)
                            .padding(.horizontal, 13)
                            .padding(.vertical, 17)
                            .allowsHitTesting(false)
                    }
                    TextEditor(text: $text)
                        .font(.body)
                        .foregroundStyle(Theme.textPrimary)
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 170)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 8)
                        .accessibilityIdentifier("diaryEditor.text")
                }
                .background(Theme.surfaceStrong.opacity(0.72), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: 16, style: .continuous)
                        .strokeBorder(Theme.stroke, lineWidth: 1)
                }
                Text("Если оставить заголовок пустым, запись получит название по дате. Пробелы по краям текста обрезаются при сохранении.")
                    .font(.caption)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Photos

    private var allPhotoCount: Int {
        keptPhotoNames.count + newPhotos.count
    }

    private var photosCard: some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "Фотографии",
                    subtitle: allPhotoCount == 0 ? "Можно добавить снимки из медиатеки" : "Выбрано: \(allPhotoCount)",
                    icon: "photo.on.rectangle.angled"
                )

                PhotosPicker(selection: $photoPickerItem, matching: .images, photoLibrary: .shared()) {
                    HStack(spacing: 8) {
                        if isLoadingPhoto {
                            ProgressView()
                                .tint(Theme.accent)
                        } else {
                            Image(systemName: "photo.badge.plus")
                                .font(.subheadline.weight(.bold))
                        }
                        Text(isLoadingPhoto ? "Загружаем фото…" : "Добавить фото")
                            .font(.system(.subheadline, design: .rounded, weight: .bold))
                    }
                    .foregroundStyle(Theme.accent)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(Theme.accent.opacity(0.10), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .disabled(isLoadingPhoto)
                .accessibilityIdentifier("diaryEditor.addPhoto")

                if let photoError {
                    NoticeBanner(text: photoError, icon: "exclamationmark.triangle.fill", tint: Theme.warning)
                }

                if allPhotoCount == 0 {
                    Text("Фото необязательны. Каждое изображение перекодируется в JPEG при сохранении, чтобы не зависеть от исходного формата.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 10) {
                            ForEach(Array(keptPhotoNames.indices), id: \.self) { index in
                                let name = keptPhotoNames[index]
                                photoThumbnail(image: appState.persistence.loadPhoto(named: name), removalLabel: "Убрать фото \(index + 1) из записи", identifier: "diaryEditor.removeExisting.\(index)") {
                                    keptPhotoNames.remove(at: index)
                                    Haptics.selection(enabled: appState.settings.hapticsEnabled)
                                }
                            }
                            ForEach(Array(newPhotos.indices), id: \.self) { index in
                                photoThumbnail(image: newPhotos[index].image, removalLabel: "Убрать новое фото \(index + 1)", identifier: "diaryEditor.removeNew.\(index)") {
                                    newPhotos.remove(at: index)
                                    Haptics.selection(enabled: appState.settings.hapticsEnabled)
                                }
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }

                Text("Удалённые из записи фотографии стираются из папки поездки только после сохранения. Новые фото сохраняются вместе с записью.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func photoThumbnail(image: UIImage?, removalLabel: String, identifier: String, onRemove: @escaping () -> Void) -> some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                VStack(spacing: 4) {
                    Image(systemName: "photo")
                        .font(.title3)
                    Text("Нет файла")
                        .font(.caption2)
                }
                .foregroundStyle(Theme.textTertiary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Theme.surfaceMuted)
            }
        }
        .frame(width: 104, height: 104)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        }
        .overlay(alignment: .topTrailing) {
            Button(action: onRemove) {
                Image(systemName: "xmark.circle.fill")
                    .font(.title3)
                    .symbolRenderingMode(.palette)
                    .foregroundStyle(Color.white, Theme.danger)
                    .shadow(color: Color.black.opacity(0.25), radius: 2, y: 1)
            }
            .buttonStyle(.plain)
            .padding(4)
            .accessibilityLabel(removalLabel)
            .accessibilityIdentifier(identifier)
        }
    }

    @MainActor
    private func loadPhoto(_ item: PhotosPickerItem) async {
        isLoadingPhoto = true
        photoError = nil
        defer {
            isLoadingPhoto = false
            photoPickerItem = nil
        }
        do {
            guard let data = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: data) else {
                photoError = "Не удалось прочитать выбранное изображение. Попробуйте другое фото."
                return
            }
            newPhotos.append(NewDiaryPhoto(data: data, image: image))
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
        } catch {
            photoError = "Не удалось загрузить фото из медиатеки: \(error.localizedDescription)"
        }
    }

    // MARK: - Save

    private func save() {
        let trimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedTitle.isEmpty || !trimmedText.isEmpty else {
            validationMessage = "Добавьте заголовок или текст записи — пустую запись сохранить нельзя."
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
            return
        }
        validationMessage = nil
        let ok = appState.saveDiaryEntry(
            tripID: tripID,
            existingID: entry?.id,
            title: trimmedTitle,
            text: trimmedText,
            placeName: placeName,
            mood: mood,
            date: date,
            newPhotoData: newPhotos.map(\.data),
            keptPhotoNames: keptPhotoNames
        )
        if ok {
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
            dismiss()
        } else {
            validationMessage = "Не удалось сохранить запись. Проверьте данные и попробуйте ещё раз."
        }
    }
}

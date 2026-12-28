import SwiftUI
import UIKit

/// Просмотр записи дневника: фотографии из локальной папки поездки, текст,
/// настроение и действия редактирования/удаления. Удаление спрашивает
/// подтверждение и стирает фотографии записи.
struct DiaryDetailSheet: View {
    let tripID: UUID
    let entryID: UUID

    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss

    @State private var showEditor = false
    @State private var showDeleteConfirm = false

    private var entry: DiaryEntry? {
        appState.trip(id: tripID)?.diary.first(where: { $0.id == entryID })
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let entry {
                    VStack(alignment: .leading, spacing: 16) {
                        headerCard(entry)
                        if !entry.photoFileNames.isEmpty {
                            photosCard(entry)
                        }
                        if !entry.text.isEmpty {
                            textCard(entry)
                        }
                        actionsCard(entry)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
                    .padding(.bottom, 28)
                    .frame(maxWidth: 640)
                    .frame(maxWidth: .infinity)
                } else {
                    EmptyStateCard(
                        icon: "book.closed.fill",
                        title: "Запись не найдена",
                        message: "Возможно, она была удалена. Закройте окно и откройте дневник заново.",
                        actionTitle: "Закрыть",
                        action: { dismiss() }
                    )
                    .padding(.horizontal, 18)
                    .padding(.top, 24)
                }
            }
            .scrollIndicators(.hidden)
            .background(AppBackground())
            .navigationTitle("Запись дневника")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Готово") { dismiss() }
                        .font(.headline)
                        .foregroundStyle(Theme.accent)
                        .accessibilityIdentifier("diaryDetail.done")
                }
            }
            .sheet(isPresented: $showEditor) {
                if let entry {
                    DiaryEditorSheet(tripID: tripID, entry: entry)
                        .environmentObject(appState)
                }
            }
            .alert("Удалить запись?", isPresented: $showDeleteConfirm) {
                Button("Отмена", role: .cancel) {}
                Button("Удалить", role: .destructive) {
                    appState.deleteDiaryEntry(tripID: tripID, entryID: entryID)
                    Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .warning)
                    dismiss()
                }
            } message: {
                Text("Запись и все её фотографии будут удалены из дневника и из папки поездки. Это действие нельзя отменить.")
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    // MARK: - Header

    private func headerCard(_ entry: DiaryEntry) -> some View {
        CardShell(padding: 18, tint: Theme.warning.opacity(0.28)) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    IconBadge(systemName: entry.mood.icon, tint: Theme.warning, size: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(entry.title)
                            .font(.system(.title2, design: .rounded, weight: .heavy))
                            .foregroundStyle(Theme.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("\(DateFormatters.dayLong.string(from: entry.date)) · \(DateFormatters.time.string(from: entry.date))")
                            .font(.subheadline)
                            .foregroundStyle(Theme.textSecondary)
                            .monospacedDigit()
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                FlowLayout(spacing: 6) {
                    TagPill(text: entry.mood.title, icon: entry.mood.icon, tint: Theme.warning)
                    if !entry.placeName.isEmpty {
                        TagPill(text: entry.placeName, icon: "mappin.and.ellipse", tint: Theme.accent)
                    }
                    if !entry.photoFileNames.isEmpty {
                        TagPill(text: "Фото: \(entry.photoFileNames.count)", icon: "photo.fill", tint: Theme.violet)
                    }
                }
            }
        }
    }

    // MARK: - Photos

    private func photosCard(_ entry: DiaryEntry) -> some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Фотографии", subtitle: "Хранятся локально в папке поездки", icon: "photo.on.rectangle.angled")
                ForEach(Array(entry.photoFileNames.indices), id: \.self) { index in
                    let name = entry.photoFileNames[index]
                    if let image = appState.persistence.loadPhoto(named: name) {
                        Image(uiImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: .infinity)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 18, style: .continuous)
                                    .strokeBorder(Theme.stroke, lineWidth: 1)
                            }
                            .accessibilityLabel("Фотография \(index + 1) к записи \(entry.title)")
                            .accessibilityIdentifier("diaryDetail.photo.\(index)")
                    } else {
                        NoticeBanner(
                            text: "Файл фотографии \(index + 1) не найден в локальной папке. Возможно, он не был перенесён из резервной копии — копия содержит только имена файлов, а не сами снимки.",
                            icon: "photo.badge.exclamationmark",
                            tint: Theme.warning
                        )
                    }
                }
            }
        }
    }

    // MARK: - Text

    private func textCard(_ entry: DiaryEntry) -> some View {
        CardShell(padding: 18) {
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Впечатления", icon: "text.alignleft")
                Text(entry.text)
                    .font(.body)
                    .foregroundStyle(Theme.textPrimary)
                    .lineSpacing(3)
                    .fixedSize(horizontal: false, vertical: true)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("diaryDetail.text")
            }
        }
    }

    // MARK: - Actions

    private func actionsCard(_ entry: DiaryEntry) -> some View {
        CardShell(padding: 16) {
            VStack(alignment: .leading, spacing: 10) {
                Button {
                    showEditor = true
                } label: {
                    Label("Редактировать запись", systemImage: "pencil")
                        .frame(maxWidth: .infinity)
                }
                .prominentAction()
                .accessibilityIdentifier("diaryDetail.edit")

                Button(role: .destructive) {
                    showDeleteConfirm = true
                } label: {
                    Label("Удалить запись", systemImage: "trash.fill")
                        .frame(maxWidth: .infinity)
                }
                .secondaryAction()
                .accessibilityIdentifier("diaryDetail.delete")

                Text("Создано: \(DateFormatters.full.string(from: entry.createdAt)). Запись хранится только в этой поездке и не отправляется в сеть.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

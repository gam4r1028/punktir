import SwiftUI
import UIKit

struct DiaryDetailTarget: Identifiable {
    let id = UUID()
    let tripID: UUID
    let entryID: UUID
}

/// Дневник поездки: список записей с датами, настроением, обложками фотографий
/// и переходом к подробному просмотру. Новые записи создаются в редакторе с
/// выбором фотографий из медиатеки.
struct DiarySectionView: View {
    let tripID: UUID

    @EnvironmentObject private var appState: AppState

    @State private var editorTarget: DiaryEditorTarget?
    @State private var detailTarget: DiaryDetailTarget?

    private var trip: Trip? { appState.trip(id: tripID) }

    var body: some View {
        if let trip {
            let entries = trip.diary.sorted {
                if $0.date != $1.date { return $0.date > $1.date }
                return $0.createdAt > $1.createdAt
            }
            let photoCount = trip.diary.reduce(0) { $0 + $1.photoFileNames.count }
            VStack(alignment: .leading, spacing: 16) {
                summaryCard(entries: entries, photoCount: photoCount)
                if entries.isEmpty {
                    CardShell(padding: 16) {
                        EmptyStateCard(
                            icon: "book.fill",
                            title: "Дневник пока пуст",
                            message: "Записывайте, что увидели и почувствовали в поездке, добавляйте фотографии и настроение. Всё хранится только на этом устройстве.",
                            actionTitle: "Новая запись",
                            action: { editorTarget = DiaryEditorTarget(tripID: tripID, entry: nil) }
                        )
                    }
                } else {
                    ForEach(Array(entries.indices), id: \.self) { index in
                        entryCard(entry: entries[index], index: index)
                    }
                }
            }
            .sheet(item: $editorTarget) { target in
                DiaryEditorSheet(tripID: target.tripID, entry: target.entry)
                    .environmentObject(appState)
            }
            .sheet(item: $detailTarget) { target in
                DiaryDetailSheet(tripID: target.tripID, entryID: target.entryID)
                    .environmentObject(appState)
            }
        } else {
            NoticeBanner(
                text: "Поездка не найдена. Вернитесь к списку поездок на вкладке «Маршрут».",
                icon: "exclamationmark.triangle.fill",
                tint: Theme.warning
            )
        }
    }

    // MARK: - Summary

    private func summaryCard(entries: [DiaryEntry], photoCount: Int) -> some View {
        CardShell(padding: 18, tint: Theme.warning.opacity(0.26)) {
            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(
                    title: "Дневник поездки",
                    subtitle: "Личные заметки и фотографии; данные не покидают устройство",
                    icon: "book.fill"
                )
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                    StatTile(title: "Записей", value: "\(entries.count)", icon: "book.pages.fill", tint: Theme.warning)
                    StatTile(title: "Фотографий", value: "\(photoCount)", icon: "photo.stack.fill", tint: Theme.violet)
                }
                if !entries.isEmpty {
                    let lastDate = entries.first?.date
                    if let lastDate {
                        Text("Последняя запись: \(DateFormatters.dayLong.string(from: lastDate))")
                            .font(.footnote.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button {
                    editorTarget = DiaryEditorTarget(tripID: tripID, entry: nil)
                } label: {
                    Label("Новая запись", systemImage: "square.and.pencil")
                        .frame(maxWidth: .infinity)
                }
                .prominentAction()
                .accessibilityIdentifier("companion.diary.add")
                Text("Фотографии сохраняются в локальной папке поездки. В резервную копию попадают только имена файлов, поэтому на другом устройстве фотографии нужно перенести отдельно.")
                    .font(.caption2)
                    .foregroundStyle(Theme.textTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    // MARK: - Entry card

    private func entryCard(entry: DiaryEntry, index: Int) -> some View {
        let coverImage = entry.photoFileNames.first.flatMap { appState.persistence.loadPhoto(named: $0) }
        let excerpt = entry.text.replacingOccurrences(of: "\n", with: " ")
        return Button {
            detailTarget = DiaryDetailTarget(tripID: tripID, entryID: entry.id)
        } label: {
            CardShell(padding: 14) {
                HStack(alignment: .top, spacing: 12) {
                    cover(entry: entry, image: coverImage)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.title)
                            .font(.system(.headline, design: .rounded, weight: .bold))
                            .foregroundStyle(Theme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                        Text("\(DateFormatters.dayShort.string(from: entry.date)) · \(DateFormatters.time.string(from: entry.date))")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                            .monospacedDigit()
                        FlowLayout(spacing: 6) {
                            TagPill(text: entry.mood.title, icon: entry.mood.icon, tint: Theme.warning)
                            if !entry.placeName.isEmpty {
                                TagPill(text: entry.placeName, icon: "mappin.and.ellipse", tint: Theme.accent)
                            }
                            if entry.photoFileNames.count > 0 {
                                TagPill(text: "Фото: \(entry.photoFileNames.count)", icon: "photo.fill", tint: Theme.violet)
                            }
                        }
                        if !excerpt.isEmpty {
                            Text(excerpt)
                                .font(.footnote)
                                .foregroundStyle(Theme.textSecondary)
                                .lineLimit(3)
                                .multilineTextAlignment(.leading)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(Theme.textTertiary)
                        .padding(.top, 4)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Запись \(entry.title), \(DateFormatters.dayLong.string(from: entry.date)), настроение \(entry.mood.title)")
        .accessibilityIdentifier("companion.diary.entry.\(index)")
    }

    @ViewBuilder
    private func cover(entry: DiaryEntry, image: UIImage?) -> some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
            } else {
                LinearGradient(
                    colors: [Theme.warning.opacity(0.30), Theme.violet.opacity(0.24)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                Image(systemName: entry.mood.icon)
                    .font(.title2)
                    .foregroundStyle(Theme.warning)
            }
        }
        .frame(width: 76, height: 76)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}

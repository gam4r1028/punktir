import SwiftUI

/// Приветственный сценарий из трёх шагов: знакомство, параметры поездки,
/// разрешения и честное объяснение возможностей приложения.
struct OnboardingView: View {
    @EnvironmentObject private var appState: AppState
    @Environment(\.motionSettings) private var motion

    @State private var step = 0
    @State private var originID = "svetlogorsk"
    @State private var destinationID = "gomel"
    @State private var outboundDate = DefaultTripFactory.suggestedDates().outbound
    @State private var returnDate = DefaultTripFactory.suggestedDates().returnDate
    @State private var budgetText = "300"
    @State private var minimumTransfer = 20
    @State private var preferredReturnHour = 18
    @State private var preferredReturnMinute = 40
    @State private var gpsEnabled = true
    @State private var notificationsEnabled = true
    @State private var validationMessage: String?

    private let stepTitles = ["Знакомство", "Поездка", "Разрешения"]
    private let featureRows: [(icon: String, title: String, subtitle: String)] = [
        ("point.topleft.down.to.point.bottomright.curvepath.fill", "Маршруты и расписание", "Прямые поезда и пересадки через Жлобин и Калинковичи. Данные — с pass.rw.by, с честной пометкой источника."),
        ("tram.fill", "Сопровождение в пути", "Этапы поездки, обратные отсчёты, GPS, напоминания и Live Activity на экране блокировки."),
        ("map.fill", "Городской режим", "Карта Гомеля, реальные места из MapKit, пеший план и обратный отсчёт до вокзала."),
        ("backpack.fill", "Компаньон", "Бюджет, подарки, список сборов и дневник с фото — всё хранится только на устройстве.")
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                header
                stepIndicator
                Group {
                    switch step {
                    case 0: welcomeStep
                    case 1: tripStep
                    default: permissionsStep
                    }
                }
                .id(step)
                .transition(.asymmetric(
                    insertion: .move(edge: .trailing).combined(with: .opacity),
                    removal: .move(edge: .leading).combined(with: .opacity)
                ))
                actionArea
                honestyFooter
            }
            .padding(.horizontal, 20)
            .padding(.top, 18)
            .padding(.bottom, 28)
            .frame(maxWidth: 640)
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .scrollDismissesKeyboard(.interactively)
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            Image("LaunchLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 52, height: 52)
                .glassSurface(in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Пунктир")
                    .font(.system(.title, design: .rounded, weight: .heavy))
                    .foregroundStyle(Theme.textPrimary)
                Text("Нативный попутчик в поездке")
                    .font(.subheadline)
                    .foregroundStyle(Theme.textSecondary)
            }
            Spacer(minLength: 0)
        }
    }

    private var stepIndicator: some View {
        HStack(spacing: 8) {
            ForEach(stepTitles.indices, id: \.self) { index in
                VStack(alignment: .leading, spacing: 6) {
                    Capsule()
                        .fill(index <= step ? Theme.accent : Theme.stroke)
                        .frame(height: 4)
                    Text(stepTitles[index])
                        .font(.caption2.weight(index == step ? .bold : .medium))
                        .foregroundStyle(index == step ? Theme.textPrimary : Theme.textTertiary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Шаг \(step + 1) из \(stepTitles.count): \(stepTitles[step])")
    }

    // MARK: - Step 0

    private var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 14) {
                TagPill(text: "Светлогорск → Гомель · 29–30 декабря", icon: "sparkles", tint: .white.opacity(0.95), filled: false)
                    .background(Color.white.opacity(0.14), in: Capsule())
                Text("Дорога становится\nпонятнее")
                    .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Соберите маршрут с пересадками, держите под рукой билеты, бюджет и подарки, а в городе — карту и план прогулки.")
                    .font(.body)
                    .foregroundStyle(.white.opacity(0.9))
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                    Text("Без покупки билетов и без выдуманных цен")
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(.white.opacity(0.86))
            }
            .padding(22)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.heroGradient, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
            }

            CardShell {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(featureRows.indices, id: \.self) { index in
                        let row = featureRows[index]
                        HStack(alignment: .top, spacing: 12) {
                            IconBadge(systemName: row.icon, tint: Theme.accent, size: 40)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(row.title)
                                    .font(.system(.subheadline, design: .rounded, weight: .bold))
                                    .foregroundStyle(Theme.textPrimary)
                                Text(row.subtitle)
                                    .font(.footnote)
                                    .foregroundStyle(Theme.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
        }
    }

    // MARK: - Step 1

    private var tripStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(
                title: "Параметры поездки",
                subtitle: "Всё можно изменить позже, пока билеты не подтверждены.",
                icon: "slider.horizontal.3"
            )

            CardShell {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Станция отправления")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                        Picker("Станция отправления", selection: $originID) {
                            ForEach(appState.allStations) { station in
                                Text(station.name).tag(station.id)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Theme.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Theme.surfaceStrong.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Theme.stroke, lineWidth: 1)
                        }
                        .accessibilityIdentifier("onboarding.origin")
                    }

                    VStack(alignment: .leading, spacing: 6) {
                        Text("Станция назначения")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Theme.textSecondary)
                        Picker("Станция назначения", selection: $destinationID) {
                            ForEach(appState.allStations) { station in
                                Text(station.name).tag(station.id)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(Theme.accent)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Theme.surfaceStrong.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(Theme.stroke, lineWidth: 1)
                        }
                        .accessibilityIdentifier("onboarding.destination")
                    }

                    HairlineDivider()

                    HStack(spacing: 12) {
                        dateBox(title: "Туда", icon: "calendar", selection: $outboundDate, identifier: "onboarding.outboundDate")
                        dateBox(title: "Обратно", icon: "calendar.badge.clock", selection: $returnDate, identifier: "onboarding.returnDate")
                    }

                    AppNumberField(title: "Бюджет поездки", placeholder: "300", text: $budgetText, icon: "banknote.fill", suffix: "BYN")
                        .accessibilityIdentifier("onboarding.budget")

                    NoticeBanner(
                        text: "Сценарий из брифа уже подставлен: Светлогорск-на-Березине — Гомель, 29 декабря туда и 30 декабря обратно. Даты можно поменять.",
                        icon: "wand.and.stars",
                        tint: Theme.violet
                    )
                }
            }

            CardShell(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("Удобные пересадки", systemImage: "arrow.triangle.swap")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Text("минимум \(minimumTransfer) мин")
                            .font(.footnote.weight(.bold).monospacedDigit())
                            .foregroundStyle(Theme.accent)
                    }
                    Stepper("Минимальный запас пересадки", value: $minimumTransfer, in: 10...60, step: 5)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                }
            }

            CardShell(padding: 16) {
                VStack(alignment: .leading, spacing: 12) {
                    Label("Ориентир для возвращения", systemImage: "clock.badge.checkmark")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Theme.textPrimary)
                    HStack(spacing: 12) {
                        Stepper("Часы", value: $preferredReturnHour, in: 0...23)
                            .font(.footnote)
                            .foregroundStyle(Theme.textSecondary)
                        Text(String(format: "%02d:%02d", preferredReturnHour, preferredReturnMinute))
                            .font(.system(.headline, design: .rounded, weight: .bold).monospacedDigit())
                            .foregroundStyle(Theme.accent)
                    }
                    Stepper("Минуты", value: $preferredReturnMinute, in: 0...55, step: 5)
                        .font(.footnote)
                        .foregroundStyle(Theme.textSecondary)
                    Text("Используется для сортировки «Пораньше домой» и подсказок. Маршруты ищутся по реальному расписанию.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                }
            }

            if let validationMessage {
                NoticeBanner(text: validationMessage, icon: "exclamationmark.triangle.fill", tint: Theme.danger)
            }
        }
    }

    private func dateBox(title: String, icon: String, selection: Binding<Date>, identifier: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon)
                .font(.caption.weight(.semibold))
                .foregroundStyle(Theme.textSecondary)
            DatePicker(title, selection: selection, displayedComponents: .date)
                .labelsHidden()
                .datePickerStyle(.compact)
                .tint(Theme.accent)
                .accessibilityIdentifier(identifier)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.surfaceStrong.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Theme.stroke, lineWidth: 1)
        }
    }

    // MARK: - Step 2

    private var permissionsStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            SectionHeader(
                title: "Разрешения и старт",
                subtitle: "Приложение спросит доступ только тогда, когда он действительно нужен.",
                icon: "checkmark.shield.fill"
            )

            CardShell {
                VStack(alignment: .leading, spacing: 14) {
                    ToggleRow(
                        title: "Геолокация",
                        subtitle: "Чтобы показывать ближайшие станции и расстояние до следующей. Координаты остаются на устройстве.",
                        icon: "location.fill",
                        isOn: $gpsEnabled
                    )
                    HairlineDivider()
                    ToggleRow(
                        title: "Напоминания",
                        subtitle: "Локальные уведомления о выходе на вокзал, пересадке и возвращении. Их можно настроить позже.",
                        icon: "bell.badge.fill",
                        isOn: $notificationsEnabled
                    )
                }
            }

            CardShell {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Ваша поездка")
                        .font(.system(.headline, design: .rounded, weight: .bold))
                        .foregroundStyle(Theme.textPrimary)
                    DetailRow(title: "Маршрут", value: "\(appState.stationName(id: originID)) — \(appState.stationName(id: destinationID))", icon: "point.topleft.down.to.point.bottomright.curvepath.fill")
                    DetailRow(title: "Туда", value: DateFormatters.dayLong.string(from: outboundDate), icon: "calendar")
                    DetailRow(title: "Обратно", value: DateFormatters.dayLong.string(from: returnDate), icon: "calendar.badge.clock")
                    DetailRow(title: "Бюджет", value: Money.format(resolvedBudget), icon: "banknote.fill")
                    DetailRow(title: "Запас пересадки", value: "\(minimumTransfer) мин", icon: "arrow.triangle.swap")
                    HairlineDivider()
                    Text("Разрешения можно выдать на следующем шаге или позже в настройках. Если отказать, приложение продолжит работать по расписанию и ручным отметкам.")
                        .font(.caption)
                        .foregroundStyle(Theme.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    // MARK: - Actions & footer

    private var actionArea: some View {
        HStack(spacing: 10) {
            if step > 0 {
                Button {
                    goBack()
                } label: {
                    Label("Назад", systemImage: "chevron.left")
                        .frame(maxWidth: .infinity)
                }
                .secondaryAction()
                .frame(maxWidth: 140)
            }
            Button {
                primaryAction()
            } label: {
                HStack(spacing: 6) {
                    Text(step == 2 ? "Начать планирование" : "Продолжить")
                    Image(systemName: step == 2 ? "arrow.right.circle.fill" : "chevron.right")
                }
                .frame(maxWidth: .infinity)
            }
            .prominentAction()
            .accessibilityIdentifier(step == 2 ? "onboarding.start" : "onboarding.next")
        }
    }

    private var honestyFooter: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Честно о данных", systemImage: "info.circle")
                .font(.caption.weight(.bold))
                .foregroundStyle(Theme.textSecondary)
            Text("«Пунктир» — неофициальный помощник и не покупает билеты. Встроенное расписание — ручной снимок pass.rw.by от 27.12.2026; кнопка «Обновить расписание» загружает актуальные страницы, если сайт не запросил проверку. Цены, наличие мест и рейтинги мест не выдумываются.")
                .font(.caption)
                .foregroundStyle(Theme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.top, 2)
    }

    // MARK: - Logic

    private var resolvedBudget: Double {
        max(0, AppNumberField.parse(budgetText) ?? 300)
    }

    private func goBack() {
        guard step > 0 else { return }
        validationMessage = nil
        Haptics.selection(enabled: appState.settings.hapticsEnabled)
        if motion.animationsEnabled {
            withAnimation(.easeInOut(duration: 0.24)) { step -= 1 }
        } else {
            step -= 1
        }
    }

    private func primaryAction() {
        validationMessage = nil
        Haptics.impact(enabled: appState.settings.hapticsEnabled, style: .light)
        if step == 1 {
            guard originID != destinationID else {
                validationMessage = "Станция отправления и назначения должны различаться."
                Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
                return
            }
            guard AppNumberField.parse(budgetText) != nil else {
                validationMessage = "Проверьте бюджет: введите число, например 300."
                Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .error)
                return
            }
            if returnDate < outboundDate {
                returnDate = outboundDate
            }
        }
        if step < 2 {
            if motion.animationsEnabled {
                withAnimation(.easeInOut(duration: 0.26)) { step += 1 }
            } else {
                step += 1
            }
        } else {
            appState.completeOnboarding(
                originID: originID,
                destinationID: destinationID,
                outboundDate: outboundDate,
                returnDate: max(outboundDate, returnDate),
                budget: resolvedBudget,
                gpsEnabled: gpsEnabled,
                notificationsEnabled: notificationsEnabled
            )
            Haptics.notify(enabled: appState.settings.hapticsEnabled, type: .success)
        }
    }
}

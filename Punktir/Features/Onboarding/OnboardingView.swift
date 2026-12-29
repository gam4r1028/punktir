import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer()
            Image("LaunchLogo")
                .resizable().scaledToFit().frame(width: 76, height: 76)
                .accessibilityHidden(true)
            Text("Ваша поездка.\nВсё под рукой.")
                .font(.system(.largeTitle, weight: .bold))
                .tracking(-1)
                .padding(.top, 30)
                .fixedSize(horizontal: false, vertical: true)
            Text("Поезда, пересадки и время вернуться.\nПунктир напомнит о главном.")
                .font(.title3).foregroundStyle(.secondary)
                .padding(.top, 18)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Label("Маршрут останется с вами даже без сети", systemImage: "iphone")
                .font(.subheadline).foregroundStyle(.secondary)
                .padding(.bottom, 24)
            Button("Начать") {
                let dates = DefaultTripFactory.suggestedDates()
                appState.completeOnboarding(
                    originID: appState.settings.defaultOriginStationID,
                    destinationID: appState.settings.defaultDestinationStationID,
                    outboundDate: dates.outbound, returnDate: dates.returnDate,
                    budget: appState.settings.defaultBudget, gpsEnabled: false, notificationsEnabled: true)
            }
            .prominentAction()
            .accessibilityIdentifier("onboarding.start")
            Text("Неофициальный помощник. Билеты покупаются на БЖД.")
                .font(.caption).foregroundStyle(.secondary)
                .frame(maxWidth: .infinity).padding(.top, 14)
        }
        .padding(.horizontal, 28).padding(.bottom, 24)
        .background(AppBackground())
    }
}

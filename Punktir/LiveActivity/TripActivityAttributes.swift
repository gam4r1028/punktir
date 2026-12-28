import Foundation
import ActivityKit

/// Атрибуты Live Activity. Файл компилируется и в основном приложении, и в
/// расширении Widget Extension, поэтому зависит только от Foundation и ActivityKit.
struct TripActivityAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var phaseRaw: String
        var phaseTitle: String
        var phaseSymbol: String
        var routeSummary: String
        var statusLine: String
        var nextStopName: String
        var nextStopTime: Date?
        var countdownTitle: String
        var countdownDate: Date?
        var legLabel: String
        var progress: Double
        var isLiveData: Bool
        var gpsStateText: String
        var updatedAt: Date
        var returnDate: Date?
    }

    var tripID: String
    var tripTitle: String
    var originName: String
    var destinationName: String
    var outboundDate: Date
    var returnDate: Date
}

import SwiftUI
import WidgetKit

/// Точка входа Widget Extension: Live Activity «Пунктира». Отдельных
/// домашних виджетов нет — расширение нужно только для Dynamic Island и
/// экрана блокировки.
@main
struct PunktirWidgetBundle: WidgetBundle {
    var body: some Widget {
        PunktirLiveActivityWidget()
    }
}

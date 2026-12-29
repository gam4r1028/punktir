import Foundation

/// Не позволяет принять старый документ WebKit за ответ на другой день/маршрут.
enum RoutePageIdentity {
    static func matches(_ href: String, request: RouteFetchRequest) -> Bool {
        guard let url = URLComponents(string: href),
              url.scheme == "https", url.host?.lowercased() == "pass.rw.by",
              url.path == "/ru/route/" || url.path == "/ru/route" else { return false }
        let items = url.queryItems ?? []
        func single(_ key: String) -> String? {
            let values = items.filter { $0.name == key }
            return values.count == 1 ? values[0].value : nil
        }
        return single("from_exp") == request.fromExpressCode
            && single("to_exp") == request.toExpressCode
            && single("date") == request.dayKey
    }
}

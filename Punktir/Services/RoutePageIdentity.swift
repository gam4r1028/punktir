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
        func matchesCode(prefix: String, express: String, esr: String?) -> Bool {
            if !express.isEmpty { return single(prefix + "_exp") == express }
            guard let esr, !esr.isEmpty else { return false }
            return single(prefix + "_esr") == esr
        }
        return matchesCode(prefix: "from", express: request.fromExpressCode, esr: request.fromESRCode)
            && matchesCode(prefix: "to", express: request.toExpressCode, esr: request.toESRCode)
            && single("date") == request.dayKey
    }
}

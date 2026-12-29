import Foundation

struct StationSuggestion: Decodable, Identifiable, Hashable {
    let name: String
    let expressCode: String
    let esrCode: String?
    let region: String
    var id: String { expressCode.isEmpty ? "esr-\(esrCode ?? name)" : expressCode }
    var isUsable: Bool {
        (expressCode.count == 7 && expressCode.allSatisfy(\.isNumber))
            || (esrCode?.count == 6 && esrCode?.allSatisfy(\.isNumber) == true)
    }

    private enum CodingKeys: String, CodingKey { case value, exp, ecp, label_tail }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        name = try c.decode(String.self, forKey: .value)
        func code(_ key: CodingKeys) -> String? {
            if let value = try? c.decode(String.self, forKey: key) { return value.isEmpty ? nil : value }
            if let value = try? c.decode(Int.self, forKey: key) { return String(value) }
            return nil
        }
        expressCode = code(.exp) ?? ""
        esrCode = code(.ecp)
        region = (try? c.decode(String.self, forKey: .label_tail)) ?? ""
    }
}

enum StationLookupService {
    /// Контракт найден в публичном WS_RW_APP.requests.stationName на pass.rw.by.
    static func url(for term: String) -> URL? {
        var url = URLComponents(string: "https://pass.rw.by/ru/ajax/autocomplete/search/")
        url?.queryItems = [URLQueryItem(name: "term", value: term)]
        return url?.url
    }

    static func decode(_ data: Data) throws -> [StationSuggestion] {
        var seen = Set<String>()
        return try JSONDecoder().decode([StationSuggestion].self, from: data)
            .filter { $0.isUsable && !$0.name.isEmpty && seen.insert($0.id).inserted }
    }

    static func search(_ term: String) async throws -> [StationSuggestion] {
        guard let url = url(for: term) else { throw BelZhDError.invalidURL }
        var request = URLRequest(url: url)
        request.timeoutInterval = 15
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse, http.statusCode == 200 else {
            throw BelZhDError.sourceReturnedNoPage
        }
        return try decode(data)
    }
}

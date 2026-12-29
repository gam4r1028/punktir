import SwiftUI
import WebKit

/// Сохранённые станции доступны без сети. Новая станция берётся из формы БЖД,
/// вместе с её кодом: пользователь никогда не вводит технические идентификаторы.
struct StationPickerSheet: View {
    let title: String
    let onSelect: (Station) -> Void
    @EnvironmentObject private var appState: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var showOfficialSearch = false
    @State private var suggestions: [StationSuggestion] = []
    @State private var isSearching = false
    @State private var searchError: String?

    private var stations: [Station] {
        appState.allStations.filter {
            query.isEmpty || $0.name.localizedCaseInsensitiveContains(query)
                || $0.shortName.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section("Сохранённые станции") {
                    ForEach(stations) { station in
                        Button {
                            onSelect(station)
                            dismiss()
                        } label: {
                            Label(station.name, systemImage: "tram")
                                .foregroundStyle(Theme.textPrimary)
                                .padding(.vertical, 6)
                        }
                    }
                }
                if query.trimmingCharacters(in: .whitespacesAndNewlines).count >= 3 {
                    Section("На БЖД") {
                        if isSearching { ProgressView("Ищем станции…") }
                        ForEach(suggestions) { suggestion in
                            Button {
                                let station = appState.rememberOfficialStation(name: suggestion.name,
                                    code: suggestion.expressCode, esr: suggestion.esrCode)
                                onSelect(station)
                                dismiss()
                            } label: {
                                VStack(alignment: .leading, spacing: 5) {
                                    Text(suggestion.name).foregroundStyle(Theme.textPrimary)
                                    if !suggestion.region.isEmpty {
                                        Text(suggestion.region).font(.caption).foregroundStyle(.secondary)
                                    }
                                }.padding(.vertical, 4)
                            }
                        }
                        if let searchError {
                            Text(searchError).font(.footnote).foregroundStyle(.secondary)
                        } else if !isSearching, suggestions.isEmpty {
                            Text("Станций не найдено").foregroundStyle(.secondary)
                        }
                    }
                }
                Section {
                    Button {
                        showOfficialSearch = true
                    } label: {
                        Label("Открыть поиск на сайте БЖД", systemImage: "safari")
                    }
                    .accessibilityIdentifier("station.searchOfficial")
                } footer: {
                    Text(query.count < 3 ? "Введите хотя бы три буквы для поиска всех станций БЖД." : "Если поиск не отвечает, выберите станцию в поле «Откуда» на сайте.")
                }
            }
            .searchable(text: $query, prompt: "Название станции")
            .task(id: query) { await search(query) }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Закрыть") { dismiss() }
                }
            }
            .sheet(isPresented: $showOfficialSearch) {
                OfficialStationPicker { name, code, esr in
                    let station = appState.rememberOfficialStation(name: name, code: code, esr: esr)
                    onSelect(station)
                    dismiss()
                }
            }
        }
    }

    private func search(_ text: String) async {
        suggestions = []
        searchError = nil
        let term = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard term.count >= 3 else { isSearching = false; return }
        isSearching = true
        defer { if !Task.isCancelled { isSearching = false } }
        do {
            try await Task.sleep(nanoseconds: 400_000_000)
            let result = try await StationLookupService.search(term)
            guard !Task.isCancelled else { return }
            suggestions = result
        } catch {
            guard !Task.isCancelled else { return }
            searchError = "БЖД сейчас не отвечает. Сохранённые станции доступны без сети."
        }
    }
}

@MainActor
private final class OfficialStationSession: NSObject, ObservableObject, WKNavigationDelegate {
    let webView = WKWebView(frame: .zero)
    @Published var error: String?
    @Published var loading = true

    override init() {
        super.init()
        webView.navigationDelegate = self
        webView.load(URLRequest(url: URL(string: "https://pass.rw.by/ru/")!))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        loading = false
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        loading = false
        self.error = "Не удалось открыть БЖД. Проверьте подключение и повторите."
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        loading = false
        self.error = "Страница не загрузилась. Попробуйте ещё раз."
    }

    func readSelection() async -> (String, String, String?)? {
        guard webView.url?.scheme == "https", webView.url?.host == "pass.rw.by" else {
            error = "Выберите станцию на официальном сайте БЖД."
            return nil
        }
        // Имена полей принадлежат реальной публичной форме pass.rw.by.
        let script = #"""
        (() => {
          const forms = Array.from(document.forms);
          const candidates = forms.filter(f => f.querySelector('[name="from_exp"]'));
          const form = candidates.find(f => {
            const input = f.querySelector('[name="from"]');
            return input && input.getBoundingClientRect().width > 0 &&
              (f.querySelector('[name="from_exp"]')?.value || f.querySelector('[name="from_esr"]')?.value);
          }) || candidates.find(f => f.querySelector('[name="from_exp"]')?.value || f.querySelector('[name="from_esr"]')?.value);
          const value = name => form?.querySelector('[name="' + name + '"]')?.value?.trim() || '';
          const query = new URL(location.href).searchParams;
          return {
            name: value('from') || query.get('from') || '',
            code: value('from_exp') || query.get('from_exp') || '',
            esr: value('from_esr') || query.get('from_esr') || ''
          };
        })()
        """#
        guard let value = try? await webView.evaluateJavaScript(script) as? [String: String],
              let name = value["name"], !name.isEmpty,
              let code = value["code"],
              ((code.count == 7 && code.allSatisfy(\.isNumber))
                || (value["esr"]?.count == 6 && value["esr"]?.allSatisfy(\.isNumber) == true)) else {
            error = "Введите название в поле «Откуда» и выберите станцию из подсказок БЖД."
            return nil
        }
        error = nil
        return (name, code, value["esr"].flatMap { $0.isEmpty ? nil : $0 })
    }
}

private struct OfficialStationWebView: UIViewRepresentable {
    let session: OfficialStationSession
    func makeUIView(context: Context) -> WKWebView { session.webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

private struct OfficialStationPicker: View {
    let onSelect: (String, String, String?) -> Void
    @StateObject private var session = OfficialStationSession()
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if session.loading { ProgressView().padding() }
                if let error = session.error {
                    Text(error).font(.footnote).foregroundStyle(Theme.warning).padding()
                    Button("Повторить") { session.webView.reload() }.padding(.bottom)
                }
                OfficialStationWebView(session: session)
            }
            .navigationTitle("Станция на БЖД")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Отмена") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Выбрать") {
                        Task {
                            if let (name, code, esr) = await session.readSelection() {
                                onSelect(name, code, esr)
                                dismiss()
                            }
                        }
                    }
                }
            }
        }
    }
}

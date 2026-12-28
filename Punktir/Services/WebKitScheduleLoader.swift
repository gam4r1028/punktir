import Foundation
import WebKit
import UIKit

@MainActor
protocol ScheduleWebLoading: AnyObject {
    func fetchRoutePages(_ requests: [RouteFetchRequest]) async throws -> [RawParsedPage]
    func clearWebsiteData() async
}

/// Загружает публичные страницы расписания pass.rw.by в скрытом WKWebView.
///
/// Загрузчик ведёт себя как обычный браузер: открывает официальную страницу
/// маршрута, даёт сайту выполнить собственные скрипты и проверку, а затем читает
/// уже отрисованный DOM. Он не подделывает токены, не решает CAPTCHA и не
/// обходит авторизацию. Если проверка не завершилась, возвращается честный
/// признак `challenge`, а приложение предлагает повторить позже или
/// импортировать снимок расписания.
@MainActor
final class WebKitScheduleLoader: NSObject, ScheduleWebLoading {
    private var webView: WKWebView?
    private var hostView: UIView?

    private struct DOMProbe: Decodable {
        var rows: [RawParsedRow]
        var notFound: Bool
        var title: String
        var bodyText: String
        var looksLikeChallenge: Bool
    }

    func fetchRoutePages(_ requests: [RouteFetchRequest]) async throws -> [RawParsedPage] {
        guard !requests.isEmpty else { return [] }
        let view = ensureWebView()
        var pages: [RawParsedPage] = []
        for request in requests {
            if Task.isCancelled { break }
            let page = await loadAndParse(request, in: view)
            pages.append(page)
        }
        if !pages.isEmpty, pages.allSatisfy({ $0.challenge == true }) {
            throw BelZhDError.verificationRequired
        }
        return pages
    }

    func clearWebsiteData() async {
        detach()
        let store = WKWebsiteDataStore.default()
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            store.removeData(ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast) {
                continuation.resume()
            }
        }
    }

    // MARK: - WebView lifecycle

    private func ensureWebView() -> WKWebView {
        if let webView { return webView }
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        configuration.defaultWebpagePreferences.allowsContentJavaScript = true
        let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: configuration)
        view.isUserInteractionEnabled = false
        view.alpha = 0.01
        view.backgroundColor = .clear
        view.isOpaque = false

        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
           let host = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first {
            view.frame = CGRect(x: -4, y: -4, width: 1, height: 1)
            host.addSubview(view)
            hostView = host
        }
        webView = view
        return view
    }

    private func detach() {
        webView?.stopLoading()
        webView?.removeFromSuperview()
        webView = nil
        hostView = nil
    }

    // MARK: - Loading one route page

    private func loadAndParse(_ request: RouteFetchRequest, in view: WKWebView) async -> RawParsedPage {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.timeoutInterval = 30
        urlRequest.cachePolicy = .reloadIgnoringLocalCacheData
        view.load(urlRequest)

        let deadline = Date().addingTimeInterval(45)
        var sawChallenge = false
        var stableEmptyPages = 0

        while Date() < deadline {
            if Task.isCancelled {
                return RawParsedPage(id: request.id, status: 0, rows: [], notFound: false, challenge: false, message: "Загрузка отменена")
            }
            try? await Task.sleep(nanoseconds: 700_000_000)

            let value = try? await view.evaluateJavaScript(Self.domParserScript)
            guard let raw = value as? String,
                  let data = raw.data(using: .utf8),
                  let probe = try? JSONDecoder().decode(DOMProbe.self, from: data) else {
                continue
            }

            let title = probe.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if probe.looksLikeChallenge || title.localizedCaseInsensitiveContains("verification") {
                // Сайт выполнил свою проверку и сейчас перезагрузит страницу.
                sawChallenge = true
                stableEmptyPages = 0
                continue
            }

            if !probe.rows.isEmpty || probe.notFound {
                return RawParsedPage(id: request.id, status: 200, rows: probe.rows, notFound: probe.notFound, challenge: false, message: nil)
            }

            // Страница расписания действительно загрузилась, но поездов нет.
            // Ждём несколько проверок, чтобы не принять ещё не отрисованную таблицу за пустой результат.
            if title.contains("Расписание"), probe.bodyText.count > 80 {
                stableEmptyPages += 1
                if stableEmptyPages >= 3 {
                    return RawParsedPage(id: request.id, status: 200, rows: [], notFound: true, challenge: false, message: nil)
                }
            } else {
                stableEmptyPages = 0
            }
        }

        if sawChallenge {
            return RawParsedPage(id: request.id, status: 200, rows: [], notFound: false, challenge: true, message: nil)
        }
        return RawParsedPage(id: request.id, status: 0, rows: [], notFound: false, challenge: false, message: "Не удалось дождаться расписания от pass.rw.by")
    }

    // MARK: - DOM parser

    /// Выполняется в контексте открытой страницы pass.rw.by и возвращает JSON
    /// с массивом `rows` в формате `RawParsedRow`.
    private static let domParserScript = #"""
    (() => {
      const clean = (v) => (v || '').replace(/\s+/g, ' ').trim();
      const wraps = Array.from(document.querySelectorAll('.sch-table__body-wrap .sch-table__row-wrap'));
      const rows = wraps.map((wrap) => {
        const row = wrap.querySelector('.sch-table__row');
        if (!row) return null;
        let number = clean((row.querySelector('.train-number') || {}).textContent);
        if (!number) number = clean(row.getAttribute('data-train-number')).split('_')[0];
        let lastName = '';
        const fares = Array.from(row.querySelectorAll('.sch-table__cell.cell-4 .sch-table__t-item')).map((item) => {
          let name = clean((item.querySelector('.sch-table__t-name') || {}).textContent);
          if (name) lastName = name; else name = lastName;
          const q = item.querySelector('.sch-table__t-quant');
          const qSpanText = q ? clean((q.querySelector('span') || {}).textContent) : '';
          const qDigits = qSpanText.replace(/\D/g, '');
          const byn = item.querySelector('[data-cost-byn]');
          let price = byn ? parseFloat(String(byn.getAttribute('data-cost-byn')).replace(',', '.')) : null;
          if (price === null || isNaN(price)) {
            const costText = clean((item.querySelector('.ticket-cost') || {}).textContent).replace(',', '.');
            const m = costText.match(/[\d]+(?:\.[\d]+)?/);
            price = m ? parseFloat(m[0]) : null;
          }
          const seatsKnown = qDigits.length > 0;
          return {
            name: name,
            price: (price === null || isNaN(price)) ? null : price,
            seats: seatsKnown ? parseInt(qDigits, 10) : null,
            seatsKnown: seatsKnown,
            currency: 'BYN'
          };
        });
        if (fares.length === 0) {
          const tickets = row.querySelector('.sch-table__cell.cell-4 .sch-table__tickets');
          const text = clean(tickets ? tickets.textContent : '');
          const m = text.match(/([\d]+[.,][\d]+)/);
          if (m) fares.push({ name: 'Полный', price: parseFloat(m[1].replace(',', '.')), seats: null, seatsKnown: false, currency: 'BYN' });
        }
        const durEl = row.querySelector('.train-duration-time');
        return {
          number: number,
          trainType: clean(row.getAttribute('data-train-type')),
          title: clean((row.querySelector('.train-route') || row.querySelector('.sch-table__route') || {}).textContent),
          dep: clean((row.querySelector('.train-from-time') || {}).textContent),
          arr: clean((row.querySelector('.train-to-time') || {}).textContent),
          from: clean((row.querySelector('.train-from-name') || {}).textContent),
          to: clean((row.querySelector('.train-to-name') || {}).textContent),
          durationMin: parseInt(durEl ? (durEl.getAttribute('data-value') || '0') : '0', 10) || 0,
          days: clean((row.querySelector('.sch-table__descr') || {}).textContent).replace('Дни курсирования:', '').trim(),
          fares: fares.filter((f) => f.price !== null && !isNaN(f.price)),
          ticketSalesAllowed: row.getAttribute('data-ticket_selling_allowed') === 'true'
        };
      }).filter(Boolean);
      const bodyText = clean(document.body ? (document.body.innerText || document.body.textContent) : '');
      const title = document.title || '';
      const notFound = rows.length === 0 && /маршрут не найден|По Вашим параметрам|не найдено|нет поездов/i.test(bodyText);
      const looksLikeChallenge = rows.length === 0 && (/hg-security/i.test(document.documentElement.innerHTML || '') || /^Verification/i.test(title));
      return JSON.stringify({ rows: rows, notFound: notFound, title: title, bodyText: bodyText.slice(0, 400), looksLikeChallenge: looksLikeChallenge });
    })()
    """#
}

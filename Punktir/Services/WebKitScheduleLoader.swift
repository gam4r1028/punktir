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
final class WebKitScheduleLoader: NSObject, ScheduleWebLoading, WKNavigationDelegate {
    private var webView: WKWebView?
    private var hostView: UIView?
    private var navigationError: String?

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { navigationError = error.localizedDescription }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        if (error as NSError).code != NSURLErrorCancelled { navigationError = error.localizedDescription }
    }

    private struct DOMProbe: Decodable {
        var rows: [RawParsedRow]
        var notFound: Bool
        var title: String
        var bodyText: String
        var looksLikeChallenge: Bool
        var href: String?
        var readyState: String?
        var sourceError: String?
    }

    func fetchRoutePages(_ requests: [RouteFetchRequest]) async throws -> [RawParsedPage] {
        guard !requests.isEmpty else { return [] }
        let view = ensureWebView()
        var pages: [RawParsedPage] = []
        for request in requests {
            if Task.isCancelled { break }
            let page = await loadAndParse(request, in: view)
            pages.append(page)
            // Проверка доступа общая для сайта. Не держим пользователя ещё
            // несколько минут в очереди одинаковых неуспешных запросов.
            if page.challenge == true || page.status == 0 { break }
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
        view.navigationDelegate = self
        view.isUserInteractionEnabled = false
        view.alpha = 0.01
        view.backgroundColor = .clear
        view.isOpaque = false

        if let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
           let host = scene.windows.first(where: \.isKeyWindow) ?? scene.windows.first {
            // Сохраняем нормальный мобильный viewport: ширина 1px меняет
            // адаптивную разметку и может скрывать тарифы ещё до разбора DOM.
            view.frame = CGRect(x: -1000, y: -1000, width: 390, height: 844)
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
        if Task.isCancelled {
            return RawParsedPage(id: request.id, status: 0, rows: [], notFound: false, challenge: false, message: "Загрузка отменена")
        }
        // Скрытый WKWebView переиспользуется между запросами. Без очистки
        // предыдущего документа первая проверка DOM могла прочитать ещё старую
        // страницу (другие станции/дату) и принять её за результат нового запроса.
        await resetDocument(in: view)
        navigationError = nil
        if Task.isCancelled {
            return RawParsedPage(id: request.id, status: 0, rows: [], notFound: false, challenge: false, message: "Загрузка отменена")
        }

        var urlRequest = URLRequest(url: request.url)
        urlRequest.timeoutInterval = 30
        urlRequest.cachePolicy = .reloadIgnoringLocalCacheData
        view.load(urlRequest)

        let deadline = Date().addingTimeInterval(45)
        var sawChallenge = false
        var previousRows: [RawParsedRow] = []
        var stableRows = 0

        while Date() < deadline {
            if let error = navigationError {
                return RawParsedPage(id: request.id, status: 0, rows: [], notFound: false, challenge: false, message: error)
            }
            if Task.isCancelled {
                return RawParsedPage(id: request.id, status: 0, rows: [], notFound: false, challenge: false, message: "Загрузка отменена")
            }
            try? await Task.sleep(nanoseconds: 600_000_000)

            let value = try? await view.evaluateJavaScript(Self.domParserScript)
            guard let raw = value as? String,
                  let data = raw.data(using: .utf8),
                  let probe = try? JSONDecoder().decode(DOMProbe.self, from: data) else {
                continue
            }

            let href = probe.href ?? ""
            if href.isEmpty || href == "about:blank" {
                stableRows = 0
                continue
            }

            let title = probe.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if probe.looksLikeChallenge || title.localizedCaseInsensitiveContains("verification") {
                // Сайт выполнил свою проверку и сейчас перезагрузит страницу.
                sawChallenge = true
                stableRows = 0
                continue
            }

            // Принимаем только DOM той страницы, которую запросили сейчас:
            // это дополнительная защита от устаревшего документа при медленной сети.
            guard isExpectedRoutePage(href, request: request) else {
                stableRows = 0
                continue
            }

            let readyState = probe.readyState ?? "complete"
            if let error = probe.sourceError, !error.isEmpty {
                return RawParsedPage(id: request.id, status: 200, rows: [], notFound: false, challenge: false, message: error)
            }
            if !probe.rows.isEmpty {
                stableRows = probe.rows == previousRows ? stableRows + 1 : 0
                previousRows = probe.rows
                if stableRows >= 2, readyState == "complete", !view.isLoading {
                    return RawParsedPage(id: request.id, status: 200, rows: probe.rows, notFound: false, challenge: false, message: nil)
                }
            }
            if probe.notFound, readyState == "complete" {
                return RawParsedPage(id: request.id, status: 200, rows: [], notFound: true, challenge: false, message: nil)
            }

            // Отсутствие знакомой разметки не означает отсутствие поездов.
            // Только явное сообщение сайта notFound подтверждает пустую выдачу.
        }

        if sawChallenge {
            return RawParsedPage(id: request.id, status: 200, rows: [], notFound: false, challenge: true, message: nil)
        }
        return RawParsedPage(id: request.id, status: 0, rows: [], notFound: false, challenge: false, message: "Не удалось дождаться расписания от pass.rw.by")
    }

    private func resetDocument(in view: WKWebView) async {
        view.stopLoading()
        view.loadHTMLString("<!doctype html><html><head><meta charset='utf-8'></head><body></body></html>", baseURL: nil)
        let deadline = Date().addingTimeInterval(2)
        while Date() < deadline {
            let value = try? await view.evaluateJavaScript("window.location.href")
            if let href = value as? String, href == "about:blank" || href.isEmpty {
                return
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    private func isExpectedRoutePage(_ href: String, request: RouteFetchRequest) -> Bool {
        RoutePageIdentity.matches(href, request: request)
    }

    // MARK: - DOM parser

    /// Используется и загрузчиком, и регрессионными тестами DOM.
    static let domParserScript = #"""
    (() => {
      const clean = (v) => String(v == null ? '' : v)
        .replace(/[\u00a0\u202f\u2009]/g, ' ')
        .replace(/\s+/g, ' ')
        .trim();

      // Понимает «14,79», «1 234,50», «14.79», «от 14,79 BYN» и не превращает
      // случайные даты/время из текста в цену.
      const parseNumber = (raw) => {
        if (raw === null || raw === undefined) return null;
        const text = String(raw).replace(/[\u00a0\u202f\u2009\s]/g, '');
        const match = text.match(/-?\d[\d.,]*/);
        if (!match) return null;
        let token = match[0].replace(/[.,]+$/, '');
        const lastComma = token.lastIndexOf(',');
        const lastDot = token.lastIndexOf('.');
        if (lastComma !== -1 && lastDot !== -1) {
          if (lastComma > lastDot) token = token.replace(/\./g, '').replace(/,/g, '.');
          else token = token.replace(/,/g, '');
        } else if (lastComma !== -1) {
          token = token.replace(/,/g, '.');
        }
        const dotCount = (token.match(/\./g) || []).length;
        if (dotCount > 1) {
          const last = token.lastIndexOf('.');
          token = token.slice(0, last).replace(/\./g, '') + token.slice(last);
        }
        const value = parseFloat(token);
        return Number.isFinite(value) ? value : null;
      };

      const normalizeCurrency = (raw) => {
        const upper = clean(raw).toUpperCase();
        if (!upper) return 'BYN';
        if (upper.indexOf('BYN') !== -1) return 'BYN';
        const letters = upper.replace(/[^A-Z]/g, '');
        return letters.length >= 3 ? letters.slice(0, 3) : upper;
      };

      const parseDurationMinutes = (raw) => {
        const text = clean(raw).toLowerCase();
        if (!text) return 0;
        let total = 0;
        const hours = text.match(/(\d+)\s*(?:ч|час(?:а|ов)?|h|hour(?:s)?)/);
        const minutes = text.match(/(\d+)\s*(?:мин[а-я]*|min(?:ute)?s?|m\b)/);
        if (hours) total += parseInt(hours[1], 10) * 60;
        if (minutes) total += parseInt(minutes[1], 10);
        if (total > 0) return total;
        const hm = text.match(/(\d{1,2})\s*:\s*(\d{2})/);
        if (hm) return parseInt(hm[1], 10) * 60 + parseInt(hm[2], 10);
        const onlyDigits = text.match(/^\d+$/);
        return onlyDigits ? parseInt(onlyDigits[0], 10) : 0;
      };

      const readPriceElement = (el, fallbackCurrencyEl) => {
        if (!el) return null;
        const attr = el.hasAttribute('data-cost-byn') ? el.getAttribute('data-cost-byn') : null;
        const bynPrice = attr !== null && clean(attr) !== '' ? parseNumber(attr) : null;
        let price = bynPrice;
        if (price === null) {
          const costEl = el.querySelector ? el.querySelector('.ticket-cost') : null;
          price = parseNumber(costEl ? costEl.textContent : el.textContent);
        }
        if (price === null) return null;
        const currencyEl = (el.querySelector && el.querySelector('.ticket-currency')) || fallbackCurrencyEl;
        const currencyAttr = el.getAttribute('data-currency-byn');
        const currencyText = currencyEl && currencyEl.textContent ? currencyEl.textContent : '';
        return {
          price: price,
          currency: bynPrice !== null ? 'BYN' : normalizeCurrency(currencyText)
        };
      };

      // В одном .sch-table__t-item сайт может показать несколько цен
      // (например, два тарифа для одной категории мест). Сохраняем каждую
      // уникальную цену, но не считаем дубликатом одну и ту же цену.
      const readFarePrices = (item) => {
        const results = [];
        const seen = new Set();
        const add = (entry) => {
          if (!entry || entry.price === null || !Number.isFinite(entry.price) || entry.price < 0) return;
          const key = entry.currency + '|' + entry.price.toFixed(4);
          if (seen.has(key)) return;
          seen.add(key);
          results.push(entry);
        };
        const bynEls = Array.from(item.querySelectorAll('[data-cost-byn]'));
        if (bynEls.length) {
          bynEls.forEach((el) => add(readPriceElement(el, null)));
        } else {
          const costEls = Array.from(item.querySelectorAll('.ticket-cost'));
          const fallbackCurrencyEl = item.querySelector('.ticket-currency');
          costEls.forEach((el) => {
            const wrap = el.closest('.ticket-wrap') || item;
            const currencyEl = wrap.querySelector('.ticket-currency') || fallbackCurrencyEl;
            add({
              price: parseNumber(el.textContent),
              currency: normalizeCurrency(currencyEl ? currencyEl.textContent : '')
            });
          });
          if (costEls.length === 0 && item.hasAttribute('data-cost-byn')) {
            add(readPriceElement(item, null));
          }
        }
        return results;
      };

      const knownTypes = [
        'regional_economy',
        'regional_business',
        'interregional_economy',
        'interregional_business',
        'international'
      ];

      let wrapNodes = Array.from(document.querySelectorAll('.sch-table__body-wrap .sch-table__row-wrap'));
      if (wrapNodes.length === 0) {
        const directRows = Array.from(document.querySelectorAll(
          '.sch-table__body-wrap .sch-table__row, .sch-table__row[data-train-number]'
        ));
        wrapNodes = directRows.map((row) => row.closest('.sch-table__row-wrap') || row);
      }

      const seenRows = new Set();
      const rows = [];
      wrapNodes.forEach((wrap) => {
        const row = wrap.classList && wrap.classList.contains('sch-table__row')
          ? wrap
          : wrap.querySelector('.sch-table__row');
        if (!row) return;
        if (wrap.hidden || wrap.getAttribute('aria-hidden') === 'true') return;

        const trainIdAttr = clean(row.getAttribute('data-train-id'));
        let number = clean((row.querySelector('.train-number') || {}).textContent);
        if (!number) {
          // У региональных поездов data-train-number может быть длинным
          // идентификатором нитки вида «6421_1_9614068_g25_4».
          const rawDataNumber = clean(row.getAttribute('data-train-number'));
          number = rawDataNumber ? clean(rawDataNumber.split('_')[0]) : '';
        }
        if (!number) {
          const link = row.querySelector('a[href*="train="]');
          if (link) {
            try {
              const linkURL = new URL(link.getAttribute('href'), location.href);
              number = clean(linkURL.searchParams.get('train'));
            } catch (e) {}
          }
        }
        if (!number && trainIdAttr.indexOf('_') !== -1) {
          const parts = trainIdAttr.split('_');
          number = clean(parts.length > 1 ? parts[1] : '');
        }
        const routeText = clean((row.querySelector('.sch-table__route') || {}).textContent);
        if (!number && routeText) {
          const numberMatch = routeText.match(/^(\d+[A-Za-zА-Яа-яЁё]?)/);
          if (numberMatch) number = numberMatch[1];
        }

        const depEl = row.querySelector('.train-from-time')
          || row.querySelector('.sch-table__col.departure .sch-table__time');
        const arrEl = row.querySelector('.train-to-time')
          || row.querySelector('.sch-table__col.arrival .sch-table__time');
        const dep = clean(depEl ? depEl.textContent : '');
        const arr = clean(arrEl ? arrEl.textContent : '');

        const rowKey = trainIdAttr || (number + '|' + dep + '|' + arr);
        if (seenRows.has(rowKey)) return;
        seenRows.add(rowKey);

        let title = clean((row.querySelector('.train-route') || {}).textContent);
        if (!title && routeText) {
          title = (number && routeText.indexOf(number) === 0)
            ? clean(routeText.slice(number.length))
            : routeText;
        }

        let trainType = clean(row.getAttribute('data-train-type'));
        if (!trainType) {
          const classTokens = (clean(wrap.className) + ' ' + clean(row.className)).split(' ');
          trainType = knownTypes.find((type) => classTokens.indexOf(type) !== -1) || '';
        }

        const salesAttr = row.getAttribute('data-ticket_selling_allowed');
        let ticketSalesAllowed = false;
        if (salesAttr !== null && clean(salesAttr) !== '') {
          ticketSalesAllowed = /^(true|1|yes|да)$/i.test(clean(salesAttr));
        } else {
          ticketSalesAllowed = !!row.querySelector('.js-sch-item-form, .btn-index, .sch-table__btn-wrap .btn');
        }

        const cell4 = row.querySelector('.sch-table__cell.cell-4')
          || row.querySelector('.sch-table__tickets')
          || row;
        const nameByCarType = {};
        let lastName = '';
        const fares = [];
        Array.from(cell4.querySelectorAll('.sch-table__t-item')).forEach((item) => {
          let name = clean((item.querySelector('.sch-table__t-name') || {}).textContent);
          const quant = item.querySelector('.sch-table__t-quant') || item.querySelector('[data-car-type]');
          const carType = quant ? clean(quant.getAttribute('data-car-type')) : '';
          if (name) {
            lastName = name;
            if (carType) nameByCarType[carType] = name;
          } else if (carType && nameByCarType[carType]) {
            // Пустое имя — продолжение тарифа той же категории вагона
            // (например, дополнительные места того же класса).
            name = nameByCarType[carType];
          } else if (lastName) {
            name = lastName;
          } else {
            name = 'Полный';
          }

          let quantText = '';
          if (quant) {
            const quantSpan = quant.querySelector('span');
            quantText = clean(quantSpan ? quantSpan.textContent : '');
            if (!quantText) quantText = clean(quant.textContent);
          }
          const seatsMatch = quantText.match(/^(\d+)(?:\s*(?:мест[а-я]*|seats?))?$/i);
          const noSeats = /^(?:мест нет|нет мест|нет|распродано|sold out)$/i.test(quantText);
          const seatsKnown = !!seatsMatch || noSeats;
          const seats = seatsMatch ? parseInt(seatsMatch[0], 10) : noSeats ? 0 : null;
          readFarePrices(item).forEach((priceInfo) => {
            fares.push({
              name: name,
              price: priceInfo.price,
              seats: seats,
              seatsKnown: seatsKnown,
              currency: priceInfo.currency
            });
          });
        });

        if (fares.length === 0) {
          // Резерв для разметки без .sch-table__t-item: берём только узлы
          // цены (.ticket-cost / [data-cost-byn]), а не произвольные цифры текста.
          const tickets = cell4.querySelector('.sch-table__tickets') || cell4;
          const priceEls = Array.from(tickets.querySelectorAll('[data-cost-byn]'));
          const fallbackEls = priceEls.length
            ? priceEls
            : Array.from(tickets.querySelectorAll('.ticket-cost'));
          fallbackEls.forEach((el) => {
            const primary = el.hasAttribute('data-cost-byn')
              ? parseNumber(el.getAttribute('data-cost-byn'))
              : null;
            const price = primary !== null ? primary : parseNumber(el.textContent);
            if (price === null || !Number.isFinite(price) || price < 0) return;
            const currencyEl = el.querySelector('.ticket-currency') || tickets.querySelector('.ticket-currency');
            const currencyAttr = el.getAttribute('data-currency-byn');
            fares.push({
              name: clean((tickets.querySelector('.sch-table__t-name') || {}).textContent) || lastName || 'Полный',
              price: price,
              seats: null,
              seatsKnown: false,
              currency: primary !== null ? 'BYN' : normalizeCurrency(currencyEl ? currencyEl.textContent : '')
            });
          });
        }

        const durationEl = row.querySelector('.train-duration-time') || row.querySelector('.sch-table__duration');
        let durationMin = 0;
        if (durationEl) {
          const rawDuration = clean(durationEl.getAttribute('data-value'));
          if (/^\d+(?:[.,]\d+)?$/.test(rawDuration)) {
            const parsed = parseFloat(rawDuration.replace(',', '.'));
            if (Number.isFinite(parsed) && parsed > 0) durationMin = Math.round(parsed);
          }
          if (!durationMin) durationMin = parseDurationMinutes(durationEl.textContent);
        }

        const daysEl = row.querySelector('.sch-table__descr');
        let days = '';
        if (daysEl) {
          const daysSpan = daysEl.querySelector('span');
          days = clean(daysSpan ? daysSpan.textContent : daysEl.textContent);
          days = days.replace(/^(?:(?:дни|режим)\s+курсирования|days\s+of\s+operation)\s*:\s*/i, '').trim();
        }

        const fromEl = row.querySelector('.train-from-name')
          || row.querySelector('.sch-table__col.departure .sch-table__station');
        const toEl = row.querySelector('.train-to-name')
          || row.querySelector('.sch-table__col.arrival .sch-table__station');

        rows.push({
          number: number,
          trainType: trainType,
          title: title,
          dep: dep,
          arr: arr,
          from: clean(fromEl ? fromEl.textContent : ''),
          to: clean(toEl ? toEl.textContent : ''),
          durationMin: durationMin,
          days: days,
          fares: fares,
          ticketSalesAllowed: ticketSalesAllowed
        });
      });

      const bodyEl = document.body;
      const bodyText = clean(bodyEl ? (bodyEl.innerText || bodyEl.textContent) : '');
      const title = document.title || '';
      const href = String(location.href || '');
      const readyState = String(document.readyState || '');
      const errorEls = Array.from(document.querySelectorAll(
        '#workarea .error_title, #workarea .b-note__text, .b-note .error_title, .sch-table__empty, .sch-table__not-found, [data-empty-state]'
      ));
      const errorText = clean(errorEls.map((el) => el.textContent || '').join(' '));
      const emptyPattern = /поездов не найдено|поезда не найдены|по вашему запросу ничего не найдено|маршрут не найден|нет поездов|ничего не найдено|не курсируют/i;
      const unavailablePattern = /информация о расписании[^.]*недоступна|сервис временно недоступен|технические работы|произошла ошибка/i;
      const sourceError = unavailablePattern.test(errorText) ? errorText : null;
      const notFound = rows.length === 0 && (emptyPattern.test(errorText) || emptyPattern.test(bodyText));
      const challengeSelector = !!document.querySelector(
        'script[src*="hg-security"], [id*="hg-security"], [class*="hg-security"], form[action*="security"], #challenge-form'
      );
      const challengeText = /проверка браузера|checking your browser|verify you are human|ddos protection|доступ ограничен|access denied/i;
      const html = document.documentElement ? document.documentElement.innerHTML : '';
      const looksLikeChallenge = rows.length === 0 && (
        challengeSelector
        || /^verification/i.test(title)
        || challengeText.test(title)
        || challengeText.test(bodyText.slice(0, 800))
        || /hg-security/i.test(html)
      );
      return JSON.stringify({
        rows: rows,
        notFound: notFound,
        title: title,
        bodyText: bodyText.slice(0, 400),
        looksLikeChallenge: looksLikeChallenge,
        href: href,
        readyState: readyState,
        sourceError: sourceError
      });
    })()
    """#
}

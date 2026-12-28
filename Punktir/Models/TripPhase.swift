import Foundation

enum TripPhase: String, Codable, CaseIterable, Identifiable, Hashable {
    case planning
    case routeSelected
    case ticketsPurchased
    case preparation
    case outbound
    case transfer
    case arrival
    case inCity
    case returnPreparation
    case returnTrip
    case returnTransfer
    case completed

    var id: String { rawValue }

    var title: String {
        switch self {
        case .planning: return "Планирование"
        case .routeSelected: return "Маршрут выбран"
        case .ticketsPurchased: return "Билеты куплены"
        case .preparation: return "Подготовка"
        case .outbound: return "В пути туда"
        case .transfer: return "Пересадка туда"
        case .arrival: return "Прибытие"
        case .inCity: return "В городе"
        case .returnPreparation: return "Пора возвращаться"
        case .returnTrip: return "В пути домой"
        case .returnTransfer: return "Пересадка обратно"
        case .completed: return "Поездка завершена"
        }
    }

    var shortTitle: String {
        switch self {
        case .planning: return "Планирование"
        case .routeSelected: return "Маршрут выбран"
        case .ticketsPurchased: return "Билеты куплены"
        case .preparation: return "Подготовка"
        case .outbound: return "Туда"
        case .transfer: return "Пересадка"
        case .arrival: return "Прибытие"
        case .inCity: return "В городе"
        case .returnPreparation: return "Возвращение"
        case .returnTrip: return "Домой"
        case .returnTransfer: return "Пересадка домой"
        case .completed: return "Завершено"
        }
    }

    var icon: String {
        switch self {
        case .planning: return "map"
        case .routeSelected: return "checkmark.circle"
        case .ticketsPurchased: return "ticket.fill"
        case .preparation: return "backpack.fill"
        case .outbound: return "tram.fill"
        case .transfer: return "arrow.triangle.swap"
        case .arrival: return "mappin.and.ellipse"
        case .inCity: return "building.2.fill"
        case .returnPreparation: return "clock.badge.exclamationmark.fill"
        case .returnTrip: return "tram.fill"
        case .returnTransfer: return "arrow.triangle.swap"
        case .completed: return "flag.checkered"
        }
    }

    var explanatoryText: String {
        switch self {
        case .planning: return "Выберите даты и найдите подходящие поезда."
        case .routeSelected: return "Маршрут закреплён. Подтвердите покупку билетов, когда будете готовы."
        case .ticketsPurchased: return "Билеты отмечены купленными. Следующий шаг — подготовка к поездке."
        case .preparation: return "Билеты и бюджет сохранены. Напоминания и Live Activity готовы к поездке."
        case .outbound: return "Сопровождение по расписанию и GPS. Следите за следующей станцией."
        case .transfer: return "Проверьте время до следующего поезда и путь к нужной платформе."
        case .arrival: return "Вы прибыли в город назначения. Городской режим включается автоматически."
        case .inCity: return "Карта города, прогулки и обратный отсчёт до поезда домой."
        case .returnPreparation: return "Скоро обратный поезд. Сверьтесь с планом и временем до вокзала."
        case .returnTrip: return "Обратная дорога. Приложение следит за станциями и пересадками."
        case .returnTransfer: return "Пересадка на обратном пути. Не пропустите следующий поезд."
        case .completed: return "Поездка в архиве. Можно посмотреть статистику и итоги бюджета."
        }
    }

    /// Этапы, во время которых поездка считается активным сопровождением.
    var isAccompanied: Bool {
        switch self {
        case .preparation, .outbound, .transfer, .arrival, .inCity, .returnPreparation, .returnTrip, .returnTransfer:
            return true
        default:
            return false
        }
    }

    var isTravel: Bool {
        switch self {
        case .outbound, .transfer, .returnTrip, .returnTransfer:
            return true
        default:
            return false
        }
    }

    var isAtDestination: Bool {
        self == .inCity || self == .returnPreparation || self == .arrival
    }
}

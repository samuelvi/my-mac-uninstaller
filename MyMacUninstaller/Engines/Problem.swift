import Foundation

func tr(_ english: String, _ spanish: String) -> String {
    Locale.preferredLanguages.first?.hasPrefix("es") == true ? spanish : english
}

struct Problem: LocalizedError, Equatable {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

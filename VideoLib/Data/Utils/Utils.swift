import Defaults
import Foundation
import SwiftSoup

extension SwiftSoup.Document {
    /// The site's sign-in page, which it shows at every address until one signs in (the old form or the new one), in
    /// place of what was asked for: «Войти» rather than «Что-то пошло не так». Safe on a page's fragment too.
    func signInCheck() throws -> SwiftSoup.Document {
        guard try select("#check-form, #loginForm, form[action$=/ajax/login/]").isEmpty() else {
            throw VideoLibError.loginRequired(Defaults[.mirror])
        }
        return self
    }

    func checker() throws -> SwiftSoup.Document {
        let body = try signInCheck().body().orThrow()

        guard try !body.select("#wrapper").isEmpty() else {
            throw VideoLibError.mirrorBanned(Defaults[.mirror])
        }

        Defaults[.isUserPremium] = try Int(body.select(".b-tophead-premuser b").text().trimmingCharacters(in: .decimalDigits.inverted))

        return self
    }
}

extension String {
    var id: String? {
        URL(string: self)?.id
    }

    var cleanPath: String? {
        URL(string: self)?.cleanPath
    }

    /// «(Дубляж)» → «Дубляж».
    var withoutBrackets: String { trimmingCharacters(in: CharacterSet(charactersIn: "() ")) }

    var isNumber: Bool {
        CharacterSet.decimalDigits.isSuperset(of: CharacterSet(charactersIn: self))
    }

    private static let shortNumberFormatter: NumberFormatter = {
        let formatter = NumberFormatter()
        formatter.decimalSeparator = "."
        formatter.allowsFloats = true
        formatter.minimumIntegerDigits = 1
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 1
        return formatter
    }()

    private static let shortNumberAbbreviations: [(threshold: Double, suffix: String)] = [
        (1_000_000_000, "B"),
        (1_000_000, "M"),
        (1000, "K"),
    ]

    var shortNumber: String {
        guard let number = Int(String(unicodeScalars.filter(CharacterSet.decimalDigits.contains))) else {
            return "0"
        }

        let value = Double(number)
        let (divisor, suffix) = Self.shortNumberAbbreviations.first { value >= $0.threshold } ?? (1, "")

        return (Self.shortNumberFormatter.string(from: NSNumber(value: value / divisor)) ?? "0") + suffix
    }

    func page(_ page: Int) -> String {
        if page > 1 {
            appending("page/\(page)/")
        } else {
            self
        }
    }

    func substringBefore(_ separator: String, includeSeparator: Bool = false) -> String {
        if let range = range(of: separator) {
            if includeSeparator {
                String(self[..<range.upperBound])
            } else {
                String(self[..<range.lowerBound])
            }
        } else {
            self
        }
    }

    func substringBeforeLast(_ separator: String, includeSeparator: Bool = false) -> String {
        if let range = range(of: separator, options: .backwards) {
            if includeSeparator {
                String(self[..<range.upperBound])
            } else {
                String(self[..<range.lowerBound])
            }
        } else {
            self
        }
    }

    func substringAfter(_ separator: String, includeSeparator: Bool = false) -> String {
        if let range = range(of: separator) {
            if includeSeparator {
                String(self[range.lowerBound...])
            } else {
                String(self[range.upperBound...])
            }
        } else {
            self
        }
    }

    func substringAfterLast(_ separator: String, includeSeparator: Bool = false) -> String {
        if let range = range(of: separator, options: .backwards) {
            if includeSeparator {
                String(self[range.lowerBound...])
            } else {
                String(self[range.upperBound...])
            }
        } else {
            self
        }
    }
}

extension Optional {
    func orThrow(
        functionName: String = #function,
        lineNumber: Int = #line,
        columnNumber: Int = #column
    ) throws -> Wrapped {
        guard let self else {
            throw VideoLibError.null(functionName, lineNumber, columnNumber)
        }

        return self
    }
}

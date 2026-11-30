//
//  DesignKeypadInput.swift
//  Meigan
//
//  Pure editing rules for the Design Mode numeric keypad.
//

import Foundation

nonisolated enum DesignKeypadInput {
    static let maxLength = 8

    enum Key: Equatable, Sendable {
        case digit(Character)
        case decimal
        case delete
    }

    /// Applies a keypad key to the current field text.
    /// A second decimal separator is ignored (the keypad also disables the key), so the
    /// field can never reach a multiple-decimal state. When `maxFractionDigits` is set,
    /// digits past that many fraction places are ignored.
    static func apply(
        _ key: Key,
        to text: String,
        decimalSeparator: String = ".",
        maxFractionDigits: Int? = nil
    ) -> String {
        switch key {
        case .delete:
            guard !text.isEmpty else { return text }
            return String(text.dropLast())

        case .decimal:
            guard canInsertDecimal(in: text, decimalSeparator: decimalSeparator) else { return text }
            let next = text.isEmpty ? "0" + decimalSeparator : text + decimalSeparator
            return cappedAppend(from: text, to: next)

        case .digit(let digit):
            guard digit >= "0", digit <= "9" else { return text }
            if let maxFractionDigits,
               let fraction = fractionDigitCount(in: text, decimalSeparator: decimalSeparator),
               fraction >= maxFractionDigits {
                return text
            }
            let next = (text == "0") ? String(digit) : text + String(digit)
            return cappedAppend(from: text, to: next)
        }
    }

    /// `false` once the text already holds a decimal separator (`.` or the locale's) or is full.
    static func canInsertDecimal(in text: String, decimalSeparator: String = ".") -> Bool {
        guard text.count < maxLength else { return false }
        return separatorRange(in: text, decimalSeparator: decimalSeparator) == nil
    }

    private static func fractionDigitCount(in text: String, decimalSeparator: String) -> Int? {
        guard let range = separatorRange(in: text, decimalSeparator: decimalSeparator) else { return nil }
        return text[range.upperBound...].count
    }

    private static func separatorRange(in text: String, decimalSeparator: String) -> Range<String.Index>? {
        text.range(of: ".") ?? (decimalSeparator.isEmpty ? nil : text.range(of: decimalSeparator))
    }

    private static func cappedAppend(from original: String, to next: String) -> String {
        next.count <= maxLength ? next : original
    }
}

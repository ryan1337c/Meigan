import Foundation
import Testing
@testable import Meigan

struct DesignKeypadInputTests {
    @Test func appendsDigitsAndDeletes() {
        #expect(DesignKeypadInput.apply(.digit("2"), to: "") == "2")
        #expect(DesignKeypadInput.apply(.digit("0"), to: "2") == "20")
        #expect(DesignKeypadInput.apply(.delete, to: "20") == "2")
        #expect(DesignKeypadInput.apply(.delete, to: "2") == "")
        #expect(DesignKeypadInput.apply(.delete, to: "") == "")
    }

    @Test func stripsALeadingZeroButAllowsADecimalFraction() {
        #expect(DesignKeypadInput.apply(.digit("5"), to: "0") == "5")
        #expect(DesignKeypadInput.apply(.digit("0"), to: "0") == "0")
        #expect(DesignKeypadInput.apply(.decimal, to: "0") == "0.")
        #expect(DesignKeypadInput.apply(.digit("5"), to: "0.") == "0.5")
    }

    @Test func decimalOnEmptyInsertsALeadingZero() {
        #expect(DesignKeypadInput.apply(.decimal, to: "") == "0.")
    }

    @Test func ignoresASecondDecimalPoint() {
        #expect(DesignKeypadInput.apply(.decimal, to: "2.5") == "2.5")
        #expect(DesignKeypadInput.apply(.decimal, to: "8.") == "8.")
        #expect(DesignKeypadInput.apply(.decimal, to: "8,5", decimalSeparator: ",") == "8,5")
    }

    @Test func decimalKeyIsDisabledOnceASeparatorExistsOrFieldIsFull() {
        #expect(DesignKeypadInput.canInsertDecimal(in: ""))
        #expect(DesignKeypadInput.canInsertDecimal(in: "8"))
        #expect(!DesignKeypadInput.canInsertDecimal(in: "8."))
        #expect(!DesignKeypadInput.canInsertDecimal(in: "8,5", decimalSeparator: ","))
        #expect(!DesignKeypadInput.canInsertDecimal(in: "12345678"))
    }

    @Test func capsFractionDigitsWhenRequested() {
        #expect(DesignKeypadInput.apply(.digit("3"), to: "8.1", maxFractionDigits: 2) == "8.13")
        #expect(DesignKeypadInput.apply(.digit("3"), to: "8.12", maxFractionDigits: 2) == "8.12")
        #expect(DesignKeypadInput.apply(.digit("4"), to: "8,5", decimalSeparator: ",", maxFractionDigits: 1) == "8,5")
        #expect(DesignKeypadInput.apply(.digit("9"), to: "12", maxFractionDigits: 1) == "129")
    }

    @Test func capsInputAtEightCharacters() {
        #expect(DesignKeypadInput.apply(.digit("9"), to: "12345678") == "12345678")
        #expect(DesignKeypadInput.apply(.decimal, to: "12345678") == "12345678")
        #expect(DesignKeypadInput.apply(.digit("1"), to: "1234567") == "12345671")
        #expect(DesignKeypadInput.apply(.delete, to: "12345678") == "1234567")
    }

    @Test func usesTheLocaleDecimalSeparator() {
        #expect(DesignKeypadInput.apply(.decimal, to: "", decimalSeparator: ",") == "0,")
        #expect(DesignKeypadInput.apply(.digit("5"), to: "0,") == "0,5")
        #expect(DesignKeypadInput.apply(.decimal, to: "0,5", decimalSeparator: ",") == "0,5")
    }
}

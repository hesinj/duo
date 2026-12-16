import Foundation

// Duo: text rules for Iranian SMS and carriers, pure so they are unit tested on Linux too (DuoTextTests).

public enum DuoText {
    /// Persian and Arabic digits as ASCII, Persian thousands separator (٬) as a comma.
    public static func latinDigits(_ s: String) -> String {
        String(s.unicodeScalars.map { u -> Character in
            switch u.value {
            case 0x06F0...0x06F9: return Character(UnicodeScalar(u.value - 0x06F0 + 48)!)
            case 0x0660...0x0669: return Character(UnicodeScalar(u.value - 0x0660 + 48)!)
            case 0x066C: return ","
            default: return Character(u)
            }
        })
    }

    /// Only the digits of a number.
    public static func digits(_ s: String) -> String { latinDigits(s).filter { $0.isASCII && $0.isNumber } }

    /// The digits of a written amount ("1,250,000" → 1250000), nil when it is not one.
    public static func amount(_ s: String) -> Int64? {
        let d = latinDigits(s).filter { $0.isASCII && $0.isNumber }
        guard !d.isEmpty, d.count <= 15 else { return nil }
        return Int64(d)
    }
}

/// Advertising and service senders (1000…, 2000…, 3000…, 5000…, 9810…, 9820…, 9830…).
public enum DuoPromo {
    public static func isServiceNumber(_ address: String) -> Bool {
        guard !address.contains(where: { $0.isLetter }) else { return false }
        // A "+" with another country code is a person abroad, never an Iranian advertising line.
        if address.hasPrefix("+") && !address.hasPrefix("+98") { return false }
        var d = DuoText.digits(address)
        if d.hasPrefix("98") && d.count > 9 { d.removeFirst(2) }
        return ["1000", "2000", "3000", "5000", "9810", "9820", "9830"].contains { d.hasPrefix($0) } && (6...12).contains(d.count)
    }

    /// One-time codes and dynamic passwords: never sorted away.
    public static func isCode(_ body: String) -> Bool {
        let b = DuoText.latinDigits(body)
        return b.contains("رمز") || b.contains("کد") || b.lowercased().contains("code") || b.lowercased().contains("otp")
    }

    /// A conversation goes to Promotions when its sender is an advertising number and its newest text is neither a
    /// one-time code nor a bank transaction.
    public static func isPromotion(address: String, lastBody: String) -> Bool {
        isServiceNumber(address) && !isCode(lastBody) && BankSms.parse(lastBody, date: Date()) == nil
    }
}

/// One deposit or withdrawal read from a bank's text.
public struct BankTxn: Equatable, Sendable {
    public var date: Date
    /// Rials (as the banks write them).
    public var amount: Int64
    public var credit: Bool
    public var balance: Int64?
    public init(date: Date, amount: Int64, credit: Bool, balance: Int64? = nil) {
        self.date = date; self.amount = amount; self.credit = credit; self.balance = balance
    }
}

public enum BankSms {
    private static let debitWords = ["برداشت", "خرید", "انتقال از", "پرداخت", "کسر"]
    private static let creditWords = ["واریز", "انتقال به", "سود", "برگشت", "افزایش"]
    /// An amount: at least 3 characters, not part of a card or account number (followed by -, * or more digits).
    private static let number = "[0-9][0-9,]{2,}(?![0-9,*-])"

    private static func firstMatch(_ pattern: String, in s: String, group: Int = 1) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
              m.numberOfRanges > group, let r = Range(m.range(at: group), in: s) else { return nil }
        return String(s[r])
    }

    /// The transaction in a bank's text, or nil (not a bank text, a one-time password, no amount).
    public static func parse(_ body: String, date: Date) -> BankTxn? {
        let s = DuoText.latinDigits(body)
        if s.contains("رمز") { return nil }
        let isDebit = debitWords.contains { s.contains($0) }
        let isCredit = creditWords.contains { s.contains($0) }
        let hasBank = isDebit || isCredit || s.contains("مانده") || s.contains("موجودی")
        guard hasBank else { return nil }
        let balance = firstMatch("(?:مانده|موجودی)[^0-9\\n]{0,15}(\(number))", in: s).flatMap(DuoText.amount)
        // The amount: after a transaction word, else a signed number ("+500,000", "250,000-").
        var amount: Int64?
        var credit: Bool?
        // "مبلغ" (amount) first: the other words may be followed by a card or account number.
        if let a = firstMatch("مبلغ[^0-9\\n]{0,20}(\(number))", in: s)
            ?? firstMatch("(?:برداشت|واریز|خرید|انتقال|پرداخت|کسر|سود)[^0-9\\n]{0,20}(\(number))", in: s) {
            amount = DuoText.amount(a)
        }
        if let signed = firstMatch("(?:^|[^0-9,*])([+-]\\s?\(number)|[0-9][0-9,]{2,}\\s?[+-](?![0-9*]))", in: s) {
            if amount == nil { amount = DuoText.amount(signed) }
            if signed.contains("+") { credit = true } else if signed.contains("-") { credit = false }
        }
        guard let amt = amount, amt >= 1000 else { return nil }
        let c = credit ?? (isCredit && !isDebit ? true : isDebit && !isCredit ? false : nil)
        guard let c else { return nil }
        return BankTxn(date: date, amount: amt, credit: c, balance: balance)
    }

    public struct Month: Equatable, Sendable {
        public var credits: Int64; public var debits: Int64; public var count: Int
        public init(credits: Int64 = 0, debits: Int64 = 0, count: Int = 0) { self.credits = credits; self.debits = debits; self.count = count }
    }

    public static func total(_ txns: [BankTxn]) -> Month {
        txns.reduce(into: Month()) { m, t in if t.credit { m.credits += t.amount } else { m.debits += t.amount }; m.count += 1 }
    }
}

/// Iran's mobile carriers: how to recognise a SIM, its colour and its carrier codes.
public enum DuoOperator: String, CaseIterable, Sendable {
    case mci, irancell, rightel, shatel

    public static func detect(carrier: String, number: String?) -> DuoOperator? {
        let c = carrier.lowercased()
        if c.contains("mci") || c.contains("hamrah") || c.contains("همراه") { return .mci }
        if c.contains("irancell") || c.contains("mtn") || c.contains("ایرانسل") { return .irancell }
        if c.contains("rightel") || c.contains("رایتل") { return .rightel }
        if c.contains("shatel") || c.contains("شاتل") { return .shatel }
        guard let number else { return nil }
        var d = DuoText.digits(number)
        if d.hasPrefix("98") { d = "0" + d.dropFirst(2) }
        guard d.count == 11, d.hasPrefix("09") else { return nil }
        let p = String(d.prefix(4))
        if p.hasPrefix("091") || ["0990", "0991", "0992", "0993", "0994"].contains(p) { return .mci }
        if ["0901", "0902", "0903", "0904", "0905", "0930", "0933", "0935", "0936", "0937", "0938", "0939", "0941"].contains(p) { return .irancell }
        if ["0920", "0921", "0922"].contains(p) { return .rightel }
        if p == "0998" { return .shatel }
        return nil
    }

    /// Red, green, blue (0–1) of the carrier's brand colour.
    public var rgb: (Double, Double, Double) {
        switch self {
        case .mci: return (0.0, 0.66, 0.88)
        case .irancell: return (1.0, 0.80, 0.02)
        case .rightel: return (0.55, 0.16, 0.55)
        case .shatel: return (0.0, 0.60, 0.42)
        }
    }

    /// The carrier's code for the credit (the owner may change it per SIM).
    public var balanceCode: String {
        switch self { case .mci: return "*140*11#"; case .irancell: return "*141*1#"; case .rightel: return "*140#"; case .shatel: return "*140#" }
    }

    /// The carrier's menu of internet packages.
    public var packagesCode: String {
        switch self { case .mci: return "*100#"; case .irancell: return "*555#"; case .rightel: return "*200#"; case .shatel: return "*100#" }
    }
}

public enum UssdBalance {
    /// The credit in a carrier's answer ("مانده اعتبار: 125,400 ریال"), with its unit, or nil.
    public static func parse(_ text: String) -> (amount: Int64, unit: String)? {
        let s = DuoText.latinDigits(text)
        let units = ["ریال", "تومان", "rial", "Rial", "IRR", "toman", "Toman"]
        let pattern = "([0-9][0-9,.]*)\\s*(\(units.joined(separator: "|")))"
        if let re = try? NSRegularExpression(pattern: pattern),
           let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)),
           let r1 = Range(m.range(at: 1), in: s), let r2 = Range(m.range(at: 2), in: s) {
            let raw = String(s[r1]).split(separator: ".").first.map(String.init) ?? ""
            if let a = DuoText.amount(raw) { return (a, String(s[r2])) }
        }
        return nil
    }
}

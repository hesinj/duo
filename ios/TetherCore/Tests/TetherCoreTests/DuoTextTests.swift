import XCTest
@testable import TetherCore

final class DuoTextTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func testDigitsAndAmounts() {
        XCTAssertEqual(DuoText.latinDigits("۰۹۱۲ ٣٤"), "0912 34")
        XCTAssertEqual(DuoText.amount("۱٬۲۵۰٬۰۰۰"), 1_250_000)
        XCTAssertNil(DuoText.amount("abc"))
    }

    func testPromotionSenders() {
        XCTAssertTrue(DuoPromo.isServiceNumber("3000123456"))
        XCTAssertTrue(DuoPromo.isServiceNumber("+9810001234"))
        XCTAssertTrue(DuoPromo.isServiceNumber("50002060"))
        XCTAssertFalse(DuoPromo.isServiceNumber("+989121234567"))
        XCTAssertFalse(DuoPromo.isServiceNumber("8282"))
        XCTAssertFalse(DuoPromo.isServiceNumber("+10000000003"), "a number abroad is a person")
        XCTAssertFalse(DuoPromo.isServiceNumber("Digikala"))
        XCTAssertTrue(DuoPromo.isPromotion(address: "300012345", lastBody: "تخفیف ویژه یلدا ۵۰٪"))
        XCTAssertFalse(DuoPromo.isPromotion(address: "300012345", lastBody: "کد تایید شما: ۱۲۳۴۵"))
        XCTAssertFalse(DuoPromo.isPromotion(address: "300012345", lastBody: "برداشت: 250,000\nمانده: 1,000,000"))
        XCTAssertFalse(DuoPromo.isPromotion(address: "09121234567", lastBody: "سلام"))
    }

    func testBankTexts() {
        let melli = "بانک ملی ایران\nبرداشت: ۱٬۵۰۰٬۰۰۰\nحساب: 0123456789\nمانده: ۱۲٬۳۴۵٬۶۷۸\n1403/09/24-12:30"
        XCTAssertEqual(BankSms.parse(melli, date: now), BankTxn(date: now, amount: 1_500_000, credit: false, balance: 12_345_678))
        let mellat = "حساب 1234*5678\nواریز 2,000,000\nمانده 5,000,000\n0924-13:45"
        XCTAssertEqual(BankSms.parse(mellat, date: now), BankTxn(date: now, amount: 2_000_000, credit: true, balance: 5_000_000))
        let signed = "حساب 0101\n+750,000\nمانده: 900,000"
        XCTAssertEqual(BankSms.parse(signed, date: now)?.credit, true)
        XCTAssertEqual(BankSms.parse(signed, date: now)?.amount, 750_000)
        let card = "خرید از کارت 6037-9918***1234\nمبلغ 320,000\nمانده 80,000"
        XCTAssertEqual(BankSms.parse(card, date: now), BankTxn(date: now, amount: 320_000, credit: false, balance: 80_000))
        XCTAssertNil(BankSms.parse("رمز پویا: 123456\nمبلغ: 1,000,000", date: now), "dynamic passwords are not transactions")
        XCTAssertNil(BankSms.parse("سلام، فردا ساعت ۵ میام", date: now))
        let m = BankSms.total([BankTxn(date: now, amount: 100_000, credit: true), BankTxn(date: now, amount: 30_000, credit: false),
                               BankTxn(date: now, amount: 20_000, credit: false)])
        XCTAssertEqual(m, BankSms.Month(credits: 100_000, debits: 50_000, count: 3))
    }

    func testOperators() {
        XCTAssertEqual(DuoOperator.detect(carrier: "IR-MCI", number: nil), .mci)
        XCTAssertEqual(DuoOperator.detect(carrier: "MTN Irancell", number: nil), .irancell)
        XCTAssertEqual(DuoOperator.detect(carrier: "RighTel", number: nil), .rightel)
        XCTAssertEqual(DuoOperator.detect(carrier: "", number: "+989351234567"), .irancell)
        XCTAssertEqual(DuoOperator.detect(carrier: "", number: "09121234567"), .mci)
        XCTAssertEqual(DuoOperator.detect(carrier: "", number: "09211234567"), .rightel)
        XCTAssertNil(DuoOperator.detect(carrier: "Vodafone", number: "+447700900123"))
        XCTAssertEqual(DuoOperator.mci.balanceCode, "*140*11#")
    }

    func testBalanceInACarrierAnswer() {
        XCTAssertEqual(UssdBalance.parse("مانده اعتبار شما: ۱۲۵٬۴۰۰ ریال")?.amount, 125_400)
        XCTAssertEqual(UssdBalance.parse("Your balance is 52,300 Rial. Valid until 1404/01/01")?.unit, "Rial")
        XCTAssertNil(UssdBalance.parse("1. Balance\n2. Packages"))
    }
}

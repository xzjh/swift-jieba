import XCTest
@testable import Jieba

final class JiebaTests: XCTestCase {
    func testPreciseCutWithHMMMatchesReferenceSamples() throws {
        let tokenizer = try JiebaTokenizer()

        XCTAssertEqual(
            tokenizer.cut("我们要不在上海给米总过个生日？", HMM: true),
            ["我们", "要", "不", "在", "上海", "给", "米", "总过", "个", "生日", "？"]
        )
        XCTAssertEqual(
            tokenizer.cut("今天在上双新所安排了见了三波人", HMM: true),
            ["今天", "在", "上", "双新", "所", "安排", "了", "见", "了", "三波", "人"]
        )
        XCTAssertEqual(
            tokenizer.cut("今天在上生新所安排了见了三波人", HMM: true),
            ["今天", "在", "上生", "新", "所", "安排", "了", "见", "了", "三波", "人"]
        )
    }

    func testPreciseCutWithoutHMMMatchesReferenceSamples() throws {
        let tokenizer = try JiebaTokenizer()

        XCTAssertEqual(
            tokenizer.cut("我们要不在上海给米总过个生日？", HMM: false),
            ["我们", "要", "不", "在", "上海", "给", "米", "总", "过", "个", "生日", "？"]
        )
        XCTAssertEqual(
            tokenizer.cut("今天在上双新所安排了见了三波人", HMM: false),
            ["今天", "在", "上", "双", "新", "所", "安排", "了", "见", "了", "三", "波", "人"]
        )
        XCTAssertEqual(
            tokenizer.cut("今天在上生新所安排了见了三波人", HMM: false),
            ["今天", "在", "上", "生", "新", "所", "安排", "了", "见", "了", "三", "波", "人"]
        )
    }

    func testMixedASCIIAndNumericCutMatchesReferenceSamples() throws {
        let tokenizer = try JiebaTokenizer()

        XCTAssertEqual(
            tokenizer.cut("abc123上海A股3.14%", HMM: true),
            ["abc123", "上海", "A股", "3.14%"]
        )
        XCTAssertEqual(
            tokenizer.cut("abc123上海A股3.14%", HMM: false),
            ["abc123", "上海", "A股", "3", ".", "14", "%"]
        )
    }

    func testPOSTokenizerWithHMMMatchesReferenceSamples() throws {
        let tokenizer = try JiebaPOSTokenizer()

        XCTAssertEqual(
            pairs(tokenizer.cut("我们要不在上海给米总过个生日？", HMM: true)),
            [
                ["我们", "r"], ["要", "v"], ["不", "d"], ["在", "p"], ["上海", "ns"],
                ["给", "p"], ["米", "m"], ["总过", "c"], ["个", "m"], ["生日", "t"], ["？", "x"],
            ]
        )
        XCTAssertEqual(
            pairs(tokenizer.cut("今天在上生新所安排了见了三波人", HMM: true)),
            [
                ["今天", "t"], ["在", "p"], ["上生", "v"], ["新所", "n"], ["安排", "v"],
                ["了见", "v"], ["了", "ul"], ["三", "m"], ["波", "j"], ["人", "n"],
            ]
        )
    }

    func testPOSTokenizerWithoutHMMMatchesReferenceSamples() throws {
        let tokenizer = try JiebaPOSTokenizer()

        XCTAssertEqual(
            pairs(tokenizer.cut("我们要不在上海给米总过个生日？", HMM: false)),
            [
                ["我们", "r"], ["要", "v"], ["不", "d"], ["在", "p"], ["上海", "ns"],
                ["给", "p"], ["米", "q"], ["总", "b"], ["过", "ug"], ["个", "q"],
                ["生日", "t"], ["？", "x"],
            ]
        )
        XCTAssertEqual(
            pairs(tokenizer.cut("今天在上双新所安排了见了三波人", HMM: false)),
            [
                ["今天", "t"], ["在", "p"], ["上", "f"], ["双", "n"], ["新", "a"],
                ["所", "c"], ["安排", "v"], ["了", "ul"], ["见", "v"], ["了", "ul"],
                ["三", "m"], ["波", "j"], ["人", "n"],
            ]
        )
    }

    func testMixedASCIIAndNumericPOSMatchesReferenceSamples() throws {
        let tokenizer = try JiebaPOSTokenizer()

        XCTAssertEqual(
            pairs(tokenizer.cut("abc123上海A股3.14%", HMM: true)),
            [["abc123", "eng"], ["上海", "ns"], ["A股", "n"], ["3.14", "m"], ["%", "x"]]
        )
        XCTAssertEqual(
            pairs(tokenizer.cut("abc123上海A股3.14%", HMM: false)),
            [["abc123", "eng"], ["上海", "ns"], ["A股", "n"], ["3", "eng"], [".", "x"], ["14", "eng"], ["%", "x"]]
        )
    }

    private func pairs(_ tokens: [POSToken]) -> [[String]] {
        tokens.map { [$0.word, $0.flag] }
    }
}

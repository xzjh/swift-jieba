import Foundation

public final class JiebaTokenizer: @unchecked Sendable {
    private let dict: JiebaDictionary
    private let hmm: JiebaHMM

    public convenience init() throws {
        try self.init(bundle: .module)
    }

    public init(bundle: Bundle) throws {
        self.dict = try JiebaDictionary.load(bundle: bundle)
        self.hmm = try JiebaHMM.load(bundle: bundle)
    }

    public func cut(_ text: String, HMM: Bool = true) -> [String] {
        cutInternal(text, useHMM: HMM)
    }

    func cutInternal(_ text: String, useHMM: Bool) -> [String] {
        var output: [String] = []
        for block in Self.blocks(in: text, matching: Self.isCutBlockScalar) {
            if block.matches {
                output.append(contentsOf: useHMM ? cutDAG(block.text) : cutDAGNoHMM(block.text))
            } else {
                output.append(contentsOf: Self.splitSkippedCutBlock(block.text))
            }
        }
        return output
    }

    func freq(_ word: String) -> Int? {
        dict.freq(word)
    }

    func wordTag(_ word: String, tags: MappedStringTable) -> String {
        tags.lookup(word) ?? "x"
    }

    private func cutDAG(_ sentence: String) -> [String] {
        let chars = Array(sentence)
        let n = chars.count
        guard n > 0 else { return [] }

        let dag = buildDAG(chars)
        let route = buildRoute(chars, dag: dag)

        var output: [String] = []
        var buffer = ""
        var x = 0
        while x < n {
            let y = route[x].end + 1
            let word = String(chars[x..<y])
            if y - x == 1 {
                buffer += word
            } else {
                flushDAGBuffer(&buffer, into: &output)
                output.append(word)
            }
            x = y
        }
        flushDAGBuffer(&buffer, into: &output)
        return output
    }

    private func cutDAGNoHMM(_ sentence: String) -> [String] {
        let chars = Array(sentence)
        let n = chars.count
        guard n > 0 else { return [] }

        let dag = buildDAG(chars)
        let route = buildRoute(chars, dag: dag)

        var output: [String] = []
        var buffer = ""
        var x = 0
        while x < n {
            let y = route[x].end + 1
            let word = String(chars[x..<y])
            if Self.isSingleASCIIAlphaNumeric(word) {
                buffer += word
            } else {
                if !buffer.isEmpty {
                    output.append(buffer)
                    buffer = ""
                }
                output.append(word)
            }
            x = y
        }
        if !buffer.isEmpty {
            output.append(buffer)
        }
        return output
    }

    private func flushDAGBuffer(_ buffer: inout String, into output: inout [String]) {
        defer { buffer = "" }
        guard !buffer.isEmpty else { return }
        let chars = Array(buffer)
        if chars.count == 1 {
            output.append(buffer)
        } else if (dict.freq(buffer) ?? 0) == 0 {
            output.append(contentsOf: hmm.cut(buffer))
        } else {
            output.append(contentsOf: chars.map(String.init))
        }
    }

    private func buildDAG(_ chars: [Character]) -> [[Int]] {
        let n = chars.count
        var dag = Array(repeating: [Int](), count: n)
        for k in 0..<n {
            var ends: [Int] = []
            var i = k
            while i < n {
                let fragment = String(chars[k...i])
                guard let freq = dict.freq(fragment) else { break }
                if freq > 0 {
                    ends.append(i)
                }
                i += 1
            }
            dag[k] = ends.isEmpty ? [k] : ends
        }
        return dag
    }

    private func buildRoute(_ chars: [Character], dag: [[Int]]) -> [(probability: Double, end: Int)] {
        let n = chars.count
        var route = Array(repeating: (probability: 0.0, end: 0), count: n + 1)
        route[n] = (0.0, 0)
        let logTotal = log(Double(dict.total))

        for index in stride(from: n - 1, through: 0, by: -1) {
            var bestProbability = -Double.infinity
            var bestEnd = index
            for end in dag[index] {
                let word = String(chars[index...end])
                let freq = max(dict.freq(word) ?? 0, 1)
                let score = log(Double(freq)) - logTotal + route[end + 1].probability
                if score > bestProbability {
                    bestProbability = score
                    bestEnd = end
                }
            }
            route[index] = (bestProbability, bestEnd)
        }
        return route
    }

    static func blocks(in text: String, matching predicate: (Unicode.Scalar) -> Bool) -> [(text: String, matches: Bool)] {
        var result: [(String, Bool)] = []
        var current = ""
        var currentMatches: Bool?

        for scalar in text.unicodeScalars {
            let matches = predicate(scalar)
            if let existing = currentMatches, existing != matches {
                result.append((current, existing))
                current = ""
            }
            current.append(Character(scalar))
            currentMatches = matches
        }
        if let currentMatches, !current.isEmpty {
            result.append((current, currentMatches))
        }
        return result
    }

    static func splitSkippedCutBlock(_ text: String) -> [String] {
        var output: [String] = []
        for scalar in text.unicodeScalars {
            output.append(String(Character(scalar)))
        }
        return output
    }

    static func isCutBlockScalar(_ scalar: Unicode.Scalar) -> Bool {
        isHan(scalar) || isASCIIAlphaNumeric(scalar) || "+#&._%-".unicodeScalars.contains(scalar)
    }

    static func isPOSBlockScalar(_ scalar: Unicode.Scalar) -> Bool {
        isHan(scalar) || isASCIIAlphaNumeric(scalar) || "+#&._".unicodeScalars.contains(scalar)
    }

    static func isHan(_ scalar: Unicode.Scalar) -> Bool {
        scalar.value >= 0x4E00 && scalar.value <= 0x9FD5
    }

    static func isASCIIAlphaNumeric(_ scalar: Unicode.Scalar) -> Bool {
        (scalar.value >= 0x30 && scalar.value <= 0x39)
            || (scalar.value >= 0x41 && scalar.value <= 0x5A)
            || (scalar.value >= 0x61 && scalar.value <= 0x7A)
    }

    static func isSingleASCIIAlphaNumeric(_ text: String) -> Bool {
        guard text.unicodeScalars.count == 1, let scalar = text.unicodeScalars.first else {
            return false
        }
        return isASCIIAlphaNumeric(scalar)
    }
}

struct JiebaDictionary: Sendable {
    static let magic = "SJBD"
    static let totalKey = "__TOTAL__"

    let table: MappedStringTable
    let total: Int

    static func load(bundle: Bundle) throws -> JiebaDictionary {
        guard let url = bundle.url(forResource: "jieba_dict", withExtension: "bin") else {
            throw JiebaLoadError.resourceNotFound("jieba_dict.bin")
        }
        let table = try MappedStringTable(url: url, expectedMagic: magic)
        return JiebaDictionary(table: table)
    }

    init(table: MappedStringTable) {
        self.table = table
        self.total = table.lookup(Self.totalKey).flatMap(Int.init) ?? 1
    }

    func freq(_ word: String) -> Int? {
        table.lookup(word).flatMap(Int.init)
    }
}

enum HMMState: String, CaseIterable, Sendable {
    case B
    case M
    case E
    case S
}

struct JiebaHMM: Sendable {
    static let magic = "SJBH"
    static let minFloat = -3.14e100

    let table: MappedStringTable
    let startP: [HMMState: Double]
    let transP: [HMMState: [HMMState: Double]]

    static func load(bundle: Bundle) throws -> JiebaHMM {
        guard let url = bundle.url(forResource: "jieba_hmm", withExtension: "bin") else {
            throw JiebaLoadError.resourceNotFound("jieba_hmm.bin")
        }
        let table = try MappedStringTable(url: url, expectedMagic: magic)
        return JiebaHMM(table: table)
    }

    init(table: MappedStringTable) {
        self.table = table
        var start: [HMMState: Double] = [:]
        for state in HMMState.allCases {
            start[state] = table.lookup("__START_\(state.rawValue)__").flatMap(Double.init) ?? Self.minFloat
        }
        self.startP = start

        var trans: [HMMState: [HMMState: Double]] = [:]
        for source in HMMState.allCases {
            var row: [HMMState: Double] = [:]
            for target in HMMState.allCases {
                row[target] = table.lookup("__TRANS_\(source.rawValue)\(target.rawValue)__").flatMap(Double.init) ?? Self.minFloat
            }
            trans[source] = row
        }
        self.transP = trans
    }

    func cut(_ text: String) -> [String] {
        var output: [String] = []
        for block in JiebaTokenizer.blocks(in: text, matching: JiebaTokenizer.isHan) {
            if block.matches {
                output.append(contentsOf: cutHanBlock(block.text))
            } else {
                output.append(contentsOf: splitFinalSkippedBlock(block.text))
            }
        }
        return output
    }

    private func cutHanBlock(_ sentence: String) -> [String] {
        let chars = Array(sentence)
        guard !chars.isEmpty else { return [] }
        let states = viterbi(chars)
        var output: [String] = []
        var begin = 0
        var next = 0
        for (index, state) in states.enumerated() {
            switch state {
            case .B:
                begin = index
            case .E:
                output.append(String(chars[begin...index]))
                next = index + 1
            case .S:
                output.append(String(chars[index]))
                next = index + 1
            case .M:
                break
            }
        }
        if next < chars.count {
            output.append(String(chars[next...]))
        }
        return output
    }

    private func viterbi(_ chars: [Character]) -> [HMMState] {
        let n = chars.count
        var scores = Array(repeating: [HMMState: Double](), count: n)
        var paths: [HMMState: [HMMState]] = [:]

        for state in HMMState.allCases {
            scores[0][state] = (startP[state] ?? Self.minFloat) + emitP(state: state, char: chars[0])
            paths[state] = [state]
        }

        guard n > 1 else {
            let best = [HMMState.E, .S].max { (scores[0][$0] ?? Self.minFloat) < (scores[0][$1] ?? Self.minFloat) } ?? .S
            return [best]
        }

        for index in 1..<n {
            var newPaths: [HMMState: [HMMState]] = [:]
            for state in HMMState.allCases {
                let emission = emitP(state: state, char: chars[index])
                var bestScore = -Double.infinity
                var bestPrevious = HMMState.S
                for previous in Self.previousStates(for: state) {
                    let score = (scores[index - 1][previous] ?? Self.minFloat)
                        + (transP[previous]?[state] ?? Self.minFloat)
                        + emission
                    if score > bestScore {
                        bestScore = score
                        bestPrevious = previous
                    }
                }
                scores[index][state] = bestScore
                newPaths[state] = (paths[bestPrevious] ?? []) + [state]
            }
            paths = newPaths
        }

        let terminal = [HMMState.E, .S].max {
            (scores[n - 1][$0] ?? Self.minFloat) < (scores[n - 1][$1] ?? Self.minFloat)
        } ?? .S
        return paths[terminal] ?? Array(repeating: .S, count: n)
    }

    private func emitP(state: HMMState, char: Character) -> Double {
        table.lookup("\(state.rawValue)\(char)").flatMap(Double.init) ?? Self.minFloat
    }

    private func splitFinalSkippedBlock(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var output: [String] = []
        var index = text.startIndex
        var plainBuffer = ""

        func flushPlain() {
            if !plainBuffer.isEmpty {
                output.append(plainBuffer)
                plainBuffer = ""
            }
        }

        while index < text.endIndex {
            if let token = Self.scanFinalSkipToken(in: text, from: index) {
                flushPlain()
                output.append(token.value)
                index = token.end
            } else {
                plainBuffer.append(text[index])
                index = text.index(after: index)
            }
        }
        flushPlain()
        return output
    }

    private static func scanFinalSkipToken(in text: String, from start: String.Index) -> (value: String, end: String.Index)? {
        var index = start
        guard index < text.endIndex, let first = text[index].unicodeScalars.first,
              JiebaTokenizer.isASCIIAlphaNumeric(first) else {
            return nil
        }

        while index < text.endIndex,
              let scalar = text[index].unicodeScalars.first,
              JiebaTokenizer.isASCIIAlphaNumeric(scalar) {
            index = text.index(after: index)
        }

        if index < text.endIndex, text[index] == "." {
            let dot = index
            var digitIndex = text.index(after: dot)
            var hasDigit = false
            while digitIndex < text.endIndex,
                  let scalar = text[digitIndex].unicodeScalars.first,
                  scalar.value >= 0x30 && scalar.value <= 0x39 {
                hasDigit = true
                digitIndex = text.index(after: digitIndex)
            }
            if hasDigit {
                index = digitIndex
            }
        }

        if index < text.endIndex, text[index] == "%" {
            index = text.index(after: index)
        }

        return (String(text[start..<index]), index)
    }

    private static func previousStates(for state: HMMState) -> [HMMState] {
        switch state {
        case .B: return [.E, .S]
        case .M: return [.M, .B]
        case .S: return [.S, .E]
        case .E: return [.B, .M]
        }
    }
}

public enum JiebaLoadError: Error, Equatable {
    case resourceNotFound(String)
}

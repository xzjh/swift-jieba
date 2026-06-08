import Foundation

public struct POSToken: Equatable, Sendable {
    public let word: String
    public let flag: String

    public init(word: String, flag: String) {
        self.word = word
        self.flag = flag
    }
}

public final class JiebaPOSTokenizer: @unchecked Sendable {
    private static let tagMagic = "SJBT"
    private let tokenizer: JiebaTokenizer
    private let tags: MappedStringTable
    private let hmm: JiebaPOSHMM

    public convenience init() throws {
        try self.init(bundle: .module)
    }

    public init(bundle: Bundle) throws {
        self.tokenizer = try JiebaTokenizer(bundle: bundle)
        guard let tagURL = bundle.url(forResource: "jieba_pos_tags", withExtension: "bin") else {
            throw JiebaLoadError.resourceNotFound("jieba_pos_tags.bin")
        }
        self.tags = try MappedStringTable(url: tagURL, expectedMagic: Self.tagMagic)
        self.hmm = try JiebaPOSHMM.load(bundle: bundle)
    }

    public func cut(_ text: String, HMM: Bool = true) -> [POSToken] {
        var output: [POSToken] = []
        for block in JiebaTokenizer.blocks(in: text, matching: JiebaTokenizer.isPOSBlockScalar) {
            if block.matches {
                output.append(contentsOf: HMM ? cutDAG(block.text) : cutDAGNoHMM(block.text))
            } else {
                output.append(contentsOf: splitSkippedInternalBlock(block.text))
            }
        }
        return output
    }

    private func cutDAG(_ sentence: String) -> [POSToken] {
        let chars = Array(sentence)
        let n = chars.count
        guard n > 0 else { return [] }

        let dag = buildDAG(chars)
        let route = buildRoute(chars, dag: dag)

        var output: [POSToken] = []
        var buffer = ""
        var x = 0
        while x < n {
            let y = route[x].end + 1
            let word = String(chars[x..<y])
            if y - x == 1 {
                buffer += word
            } else {
                flushBuffer(&buffer, into: &output)
                output.append(POSToken(word: word, flag: tag(word)))
            }
            x = y
        }
        flushBuffer(&buffer, into: &output)
        return output
    }

    private func cutDAGNoHMM(_ sentence: String) -> [POSToken] {
        let chars = Array(sentence)
        let n = chars.count
        guard n > 0 else { return [] }

        let dag = buildDAG(chars)
        let route = buildRoute(chars, dag: dag)

        var output: [POSToken] = []
        var buffer = ""
        var x = 0
        while x < n {
            let y = route[x].end + 1
            let word = String(chars[x..<y])
            if JiebaTokenizer.isSingleASCIIAlphaNumeric(word) {
                buffer += word
            } else {
                if !buffer.isEmpty {
                    output.append(POSToken(word: buffer, flag: "eng"))
                    buffer = ""
                }
                output.append(POSToken(word: word, flag: tag(word)))
            }
            x = y
        }
        if !buffer.isEmpty {
            output.append(POSToken(word: buffer, flag: "eng"))
        }
        return output
    }

    private func flushBuffer(_ buffer: inout String, into output: inout [POSToken]) {
        defer { buffer = "" }
        guard !buffer.isEmpty else { return }
        let chars = Array(buffer)
        if chars.count == 1 {
            output.append(POSToken(word: buffer, flag: tag(buffer)))
        } else if (tokenizer.freq(buffer) ?? 0) == 0 {
            output.append(contentsOf: cutDetail(buffer))
        } else {
            output.append(contentsOf: chars.map { POSToken(word: String($0), flag: tag(String($0))) })
        }
    }

    private func cutDetail(_ sentence: String) -> [POSToken] {
        var output: [POSToken] = []
        for block in JiebaTokenizer.blocks(in: sentence, matching: JiebaTokenizer.isHan) {
            if block.matches {
                output.append(contentsOf: hmm.cutHan(block.text))
            } else {
                output.append(contentsOf: splitDetailSkippedBlock(block.text))
            }
        }
        return output
    }

    private func buildDAG(_ chars: [Character]) -> [[Int]] {
        let n = chars.count
        var dag = Array(repeating: [Int](), count: n)
        for k in 0..<n {
            var ends: [Int] = []
            var i = k
            while i < n {
                let fragment = String(chars[k...i])
                guard let freq = tokenizer.freq(fragment) else { break }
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
        let logTotal = log(Double(max(tokenizer.freq(JiebaDictionary.totalKey) ?? 1, 1)))

        for index in stride(from: n - 1, through: 0, by: -1) {
            var bestProbability = -Double.infinity
            var bestEnd = index
            for end in dag[index] {
                let word = String(chars[index...end])
                let freq = max(tokenizer.freq(word) ?? 0, 1)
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

    private func tag(_ word: String) -> String {
        tags.lookup(word) ?? "x"
    }

    private func splitSkippedInternalBlock(_ text: String) -> [POSToken] {
        var output: [POSToken] = []
        for scalar in text.unicodeScalars {
            let value = String(Character(scalar))
            if scalar.value == 0x2E || (scalar.value >= 0x30 && scalar.value <= 0x39) {
                output.append(POSToken(word: value, flag: "m"))
            } else if JiebaTokenizer.isASCIIAlphaNumeric(scalar) {
                output.append(POSToken(word: value, flag: "eng"))
            } else {
                output.append(POSToken(word: value, flag: "x"))
            }
        }
        return output
    }

    private func splitDetailSkippedBlock(_ text: String) -> [POSToken] {
        var output: [POSToken] = []
        var index = text.startIndex
        while index < text.endIndex {
            let char = text[index]
            if Self.isDotOrDigit(char) {
                let start = index
                repeat {
                    index = text.index(after: index)
                } while index < text.endIndex && Self.isDotOrDigit(text[index])
                output.append(POSToken(word: String(text[start..<index]), flag: "m"))
            } else if Self.isASCIIAlphaNumeric(char) {
                let start = index
                repeat {
                    index = text.index(after: index)
                } while index < text.endIndex && Self.isASCIIAlphaNumeric(text[index])
                output.append(POSToken(word: String(text[start..<index]), flag: "eng"))
            } else {
                output.append(POSToken(word: String(char), flag: "x"))
                index = text.index(after: index)
            }
        }
        return output
    }

    private static func isDotOrDigit(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        return scalar.value == 0x2E || (scalar.value >= 0x30 && scalar.value <= 0x39)
    }

    private static func isASCIIAlphaNumeric(_ character: Character) -> Bool {
        guard let scalar = character.unicodeScalars.first else { return false }
        return JiebaTokenizer.isASCIIAlphaNumeric(scalar)
    }
}

struct POSHMMState: Hashable, Sendable {
    let id: String
    let boundary: Character
    let flag: String

    init?(_ id: String) {
        guard let separator = id.firstIndex(of: ":"),
              let boundary = id.first,
              ["B", "M", "E", "S"].contains(boundary) else {
            return nil
        }
        self.id = id
        self.boundary = boundary
        self.flag = String(id[id.index(after: separator)...])
    }
}

struct JiebaPOSHMM: Sendable {
    static let magic = "SJBP"
    static let minFloat = -3.14e100
    static let minInf = -Double.infinity

    let table: MappedStringTable
    let states: [POSHMMState]
    let stateByID: [String: POSHMMState]
    let startP: [POSHMMState: Double]
    let transP: [POSHMMState: [POSHMMState: Double]]

    static func load(bundle: Bundle) throws -> JiebaPOSHMM {
        guard let url = bundle.url(forResource: "jieba_pos_hmm", withExtension: "bin") else {
            throw JiebaLoadError.resourceNotFound("jieba_pos_hmm.bin")
        }
        let table = try MappedStringTable(url: url, expectedMagic: magic)
        return try JiebaPOSHMM(table: table)
    }

    init(table: MappedStringTable) throws {
        self.table = table
        let ids = table.lookup("__STATES__")?.split(separator: "\t").map(String.init) ?? []
        let states = ids.compactMap(POSHMMState.init)
        self.states = states
        self.stateByID = Dictionary(uniqueKeysWithValues: states.map { ($0.id, $0) })

        var start: [POSHMMState: Double] = [:]
        for state in states {
            start[state] = table.lookup("__START__\(state.id)").flatMap(Double.init) ?? Self.minFloat
        }
        self.startP = start

        var trans: [POSHMMState: [POSHMMState: Double]] = [:]
        for source in states {
            var row: [POSHMMState: Double] = [:]
            if let rawTargets = table.lookup("__NEXT__\(source.id)") {
                for targetID in rawTargets.split(separator: "\t").map(String.init) {
                    guard let target = stateByID[targetID] else { continue }
                    let value = table.lookup("__TRANS__\(source.id)=>\(target.id)").flatMap(Double.init) ?? Self.minInf
                    row[target] = value
                }
            }
            trans[source] = row
        }
        self.transP = trans
    }

    func cutHan(_ sentence: String) -> [POSToken] {
        let chars = Array(sentence)
        guard !chars.isEmpty else { return [] }
        let route = viterbi(chars)

        var output: [POSToken] = []
        var begin = 0
        var next = 0
        for (index, state) in route.enumerated() {
            switch state.boundary {
            case "B":
                begin = index
            case "E":
                output.append(POSToken(word: String(chars[begin...index]), flag: state.flag))
                next = index + 1
            case "S":
                output.append(POSToken(word: String(chars[index]), flag: state.flag))
                next = index + 1
            default:
                break
            }
        }
        if next < chars.count {
            output.append(POSToken(word: String(chars[next...]), flag: route[next].flag))
        }
        return output
    }

    private func viterbi(_ chars: [Character]) -> [POSHMMState] {
        var scores = Array(repeating: [POSHMMState: Double](), count: chars.count)
        var backPointers = Array(repeating: [POSHMMState: POSHMMState](), count: chars.count)

        for state in candidateStates(for: chars[0]) {
            scores[0][state] = (startP[state] ?? Self.minFloat) + emitP(state: state, char: chars[0])
        }

        guard chars.count > 1 else {
            return [scores[0].max { $0.value < $1.value }?.key ?? states[0]]
        }

        for index in 1..<chars.count {
            let previousStates = scores[index - 1].keys.filter { !(transP[$0] ?? [:]).isEmpty }
            let expectedNext = Set(previousStates.flatMap { (transP[$0] ?? [:]).keys })
            var observed = Set(candidateStates(for: chars[index])).intersection(expectedNext)
            if observed.isEmpty {
                observed = expectedNext.isEmpty ? Set(states) : expectedNext
            }

            for state in observed {
                var bestScore = -Double.infinity
                var bestPrevious: POSHMMState?
                for previous in previousStates {
                    let score = (scores[index - 1][previous] ?? Self.minInf)
                        + (transP[previous]?[state] ?? Self.minInf)
                        + emitP(state: state, char: chars[index])
                    if score > bestScore {
                        bestScore = score
                        bestPrevious = previous
                    }
                }
                scores[index][state] = bestScore
                if let bestPrevious {
                    backPointers[index][state] = bestPrevious
                }
            }
        }

        guard var current = scores[chars.count - 1].max(by: { $0.value < $1.value })?.key else {
            return Array(repeating: states[0], count: chars.count)
        }

        var route = Array(repeating: current, count: chars.count)
        for index in stride(from: chars.count - 1, through: 0, by: -1) {
            route[index] = current
            if index > 0, let previous = backPointers[index][current] {
                current = previous
            }
        }
        return route
    }

    private func candidateStates(for char: Character) -> [POSHMMState] {
        let raw = table.lookup("__CHAR__\(char)")?.split(separator: "\t").map(String.init)
        let candidates = raw?.compactMap { stateByID[$0] } ?? []
        return candidates.isEmpty ? states : candidates
    }

    private func emitP(state: POSHMMState, char: Character) -> Double {
        table.lookup("__EMIT__\(state.id)=>\(char)").flatMap(Double.init) ?? Self.minFloat
    }
}

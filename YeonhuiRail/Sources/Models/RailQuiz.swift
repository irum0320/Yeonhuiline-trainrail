import Foundation

struct QuizQuestion: Equatable {
    let topic: String
    let prompt: String
    let correct: String
    let choices: [String]
    let explanation: String
    let source: String
}

final class QuizRound {
    let questions: [QuizQuestion]
    let shuffledChoices: [[String]]
    private(set) var score: Int = 0
    private(set) var failed: Bool = false

    init(questions: [QuizQuestion]) {
        self.questions = questions
        self.shuffledChoices = questions.map { $0.choices.shuffled() }
    }

    var passed: Bool { score == 3 }

    var current: QuizQuestion? {
        (failed || passed) ? nil : questions[score]
    }

    var options: [String] {
        current == nil ? [] : shuffledChoices[score]
    }

    func answer(question: QuizQuestion, choice: String) -> Bool {
        guard current == question, question.choices.contains(choice) else { return false }
        if choice == question.correct {
            score += 1
        } else {
            failed = true
        }
        return true
    }
}

final class RailQuizBank {
    private static let files = ["quiz-korea", "quiz-steam", "quiz-rules"]
    private let bank: [QuizQuestion]
    private var previous: [QuizQuestion] = []

    init() {
        var all: [QuizQuestion] = []
        for name in Self.files {
            guard let url = Bundle.main.url(forResource: name, withExtension: "tsv", subdirectory: "WebAssets")
                ?? Bundle.main.url(forResource: name, withExtension: "tsv"),
                  let text = try? String(contentsOf: url, encoding: .utf8) else { continue }
            for line in text.components(separatedBy: .newlines) where !line.isEmpty {
                let cols = line.components(separatedBy: "\t")
                guard cols.count >= 8 else { continue }
                all.append(QuizQuestion(
                    topic: cols[0],
                    prompt: cols[1],
                    correct: cols[2],
                    choices: Array(cols[2..<6]),
                    explanation: cols[6],
                    source: cols[7]
                ))
            }
        }
        self.bank = all
    }

    func draw() -> QuizRound {
        var pool = bank
        if pool.count >= 6 {
            pool.removeAll { previous.contains($0) }
        }
        pool.shuffle()
        let selected = Array(pool.prefix(3))
        previous = selected
        return QuizRound(questions: selected)
    }
}

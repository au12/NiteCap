import Foundation

/// One brightness level.
public enum Rung: Codable, Equatable, Hashable, Sendable {
    case off
    /// Below the macOS minimum: the backlight hardware held at this step.
    case dim(Int)
    /// A level macOS can set by itself, 0...1.
    case normal(Float)

    public var isDim: Bool { if case .dim = self { return true }; return false }

    /// Sorts every level from dark to bright.
    var order: Double {
        switch self {
        case .off: return -1000
        case .dim(let step): return -500 + Double(step)
        case .normal(let value): return Double(value)
        }
    }
}

/// Every level on this Mac, from off to full.
public struct Ladder: Equatable, Sendable {
    /// The lowest level macOS itself will hold.
    public static let macMinimum: Float = 0.022
    public static let defaultFloorStep = 58     // measured on a 2024 MacBook Pro; learned on each Mac

    public let rungs: [Rung]
    /// The hardware step the macOS minimum lands on.
    public let floorStep: Int

    public init(floorStep: Int, dimAvailable: Bool = true, maxDim: Int = 10) {
        self.floorStep = floorStep
        var list: [Rung] = [.off]
        if dimAvailable { list += Ladder.dimSteps(below: floorStep, count: maxDim).map { .dim($0) } }
        list.append(.normal(Ladder.macMinimum))
        list += (1...16).map { .normal(Float($0) / 16) }
        rungs = list
    }

    /// Steps from 2 up to just under the minimum, closer together at the dark end where the eye is pickier.
    static func dimSteps(below floor: Int, count: Int) -> [Int] {
        guard floor > 2 else { return [] }
        let all = Array(2..<floor)
        guard all.count > count else { return all }
        let low = 2.0, high = Double(floor - 1)
        var out: [Int] = []
        for i in 0..<count {
            let ideal = Int((low * pow(high / low, Double(i) / Double(count - 1))).rounded())
            out.append(min(max(ideal, (out.last ?? 1) + 1), floor - 1))
        }
        return Array(Set(out)).sorted()
    }

    public var firstNormalIndex: Int { rungs.firstIndex { if case .normal = $0 { return true }; return false }! }

    /// The closest level on this ladder. A saved level survives a change of ladder this way.
    public func index(of rung: Rung) -> Int {
        if let exact = rungs.firstIndex(of: rung) { return exact }
        let sameKind = rungs.indices.filter { rungs[$0].isDim == rung.isDim && rungs[$0] != .off }
        if sameKind.isEmpty { return firstNormalIndex }
        return sameKind.min { abs(rungs[$0].order - rung.order) < abs(rungs[$1].order - rung.order) }!
    }

    public func moved(from rung: Rung, by delta: Int) -> Rung {
        rungs[min(max(index(of: rung) + delta, 0), rungs.count - 1)]
    }

    public func nearestNormal(to value: Float) -> Rung {
        if value < Ladder.macMinimum / 2 { return .off }
        return index(of: .normal(value)) |> { rungs[$0] }
    }

    public func name(_ rung: Rung) -> String {
        switch rung {
        case .off: return "Off"
        case .dim:
            let n = index(of: rung)
            return "Extra dim \(n) of \(firstNormalIndex - 1)"
        case .normal(let v):
            if v == Ladder.macMinimum { return "macOS minimum" }
            return "\(Int((v * 100).rounded()))%"
        }
    }
}

infix operator |>: AdditionPrecedence
private func |> <A, B>(a: A, f: (A) -> B) -> B { f(a) }

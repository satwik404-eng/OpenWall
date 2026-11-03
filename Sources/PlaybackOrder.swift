import Foundation

// A separate order per display keeps Previous meaningful while shuffle is on.
struct PlaybackOrder {
    private var bag: [String] = []
    private var history: [String] = []
    private var future: [String] = []

    mutating func record(current: String?, selected: String) {
        if let current, current != selected { history.append(current) }
        if history.count > 200 { history.removeFirst(history.count - 200) }
        future.removeAll()
        bag.removeAll { $0 == selected }
    }
    mutating func next(current: String?, candidates: [String], shuffled: Bool) -> String? {
        guard !candidates.isEmpty else { return nil }
        future.removeAll { !candidates.contains($0) }
        let result: String
        if let revisited = future.popLast() { result = revisited }
        else if shuffled {
            bag.removeAll { !candidates.contains($0) || $0 == current }
            if bag.isEmpty { bag = candidates.filter { $0 != current }.shuffled() }
            result = bag.isEmpty ? candidates[0] : bag.removeFirst()
        } else {
            let index = current.flatMap { candidates.firstIndex(of: $0) } ?? -1
            result = candidates[(index + 1) % candidates.count]
        }
        if let current, current != result { history.append(current) }
        if history.count > 200 { history.removeFirst(history.count - 200) }
        return result
    }
    mutating func previous(current: String?, candidates: [String]) -> String? {
        guard !candidates.isEmpty else { return nil }
        history.removeAll { !candidates.contains($0) }
        let index = current.flatMap { candidates.firstIndex(of: $0) } ?? 0
        let result = history.popLast() ?? candidates[(index - 1 + candidates.count) % candidates.count]
        if let current, current != result { future.append(current) }
        return result
    }
}

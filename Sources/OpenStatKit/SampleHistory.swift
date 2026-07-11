import Foundation

/// A fixed-capacity ring of recent samples, oldest → newest. Modules keep one per graphed series
/// to feed `GraphSpec.values`.
public struct SampleHistory {
    public private(set) var values: [Double]
    public let capacity: Int

    public init(capacity: Int) {
        self.capacity = max(1, capacity)
        self.values = []
    }

    public mutating func push(_ value: Double) {
        values.append(value)
        if values.count > capacity {
            values.removeFirst(values.count - capacity)
        }
    }

    /// Scale each sample to 0...1 against `max` (e.g. 1.0 for fractions, 100 for percentages).
    /// Returns all-zero if `max <= 0`.
    public func normalized(max: Double) -> [Double] {
        guard max > 0 else { return values.map { _ in 0 } }
        return values.map { Swift.max(0, Swift.min(1, $0 / max)) }
    }
}

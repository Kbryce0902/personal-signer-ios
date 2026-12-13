import Foundation

@main struct QueueChecks {
    static func main() throws {
        enum WriteError: Error { case unavailable }
        var queue = ReviewQueue<Int>()
        var saved = [Int]()
        queue.begin([])
        precondition(queue.current == nil)
        queue.begin([8, 4, 3, 6])
        precondition(queue.current == 8 && queue.progress == "Photo 1 of 4" && queue.isBatch)
        let first = queue.ticket
        queue.retry(cutout: false)
        precondition(!queue.accepts(first) && !queue.cutout && queue.current == 8)
        try queue.advance(first) { fatalError("Stale completion") }
        let second = queue.ticket
        do { try queue.advance(second) { throw WriteError.unavailable } } catch WriteError.unavailable {}
        precondition(queue.accepts(second) && queue.added == 0 && queue.current == 8)
        try queue.advance(second) { saved.append(8) }
        try queue.advance(second) { fatalError("Double tap") }
        precondition(queue.current == 4 && queue.added == 1 && queue.cutout)
        try queue.advance(queue.ticket) // Skip
        precondition(queue.current == 3 && queue.added == 1 && !queue.isLast)
        try queue.advance(queue.ticket) { saved.append(3) }
        precondition(queue.isLast && queue.progress == "Photo 4 of 4")
        try queue.advance(queue.ticket) { saved.append(6) }
        precondition(queue.current == nil && saved == [8,3,6] && queue.added == 3)
        queue.begin([5])
        precondition(!queue.isBatch && queue.isLast && queue.added == 0)
        let abandoned = queue.ticket
        queue.begin(Array(0..<100))
        try queue.advance(abandoned) { fatalError("Abandoned session") }
        for i in 0..<100 {
            precondition(queue.current == i)
            try queue.advance(queue.ticket) { saved.append(i) }
        }
        precondition(queue.current == nil && saved.count == 103)
        print("Review queue passed ordered selection, retry, skip, failed write, stale token, cancellation, single and 100-photo checks")
    }
}

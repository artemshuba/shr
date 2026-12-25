/// Lets a few tests render at once. The others wait for their turn.
actor RenderSlots {
    /// The slots of the process. More of them take more memory and save no time, because all tests share one GPU.
    static let shared = RenderSlots(count: 4)

    private var free: Int
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(count: Int) {
        free = count
    }

    /// Waits for a free slot. Every call needs a call of ``leave()`` later.
    func enter() async {
        guard free == 0 else {
            free -= 1
            return
        }

        await withCheckedContinuation { waiting.append($0) }
    }

    /// Hands the slot to the test that has waited longest.
    func leave() {
        guard !waiting.isEmpty else {
            free += 1
            return
        }

        waiting.removeFirst().resume()
    }
}

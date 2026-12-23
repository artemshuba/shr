import SHCore
import Testing

private func admissions(_ gate: inout UpdateGate, updates: Int) -> [Bool] {
    var results: [Bool] = []
    for _ in 0..<updates { results.append(gate.admitsUpdate()) }
    return results
}

@Test func gateDropsTheDeltaThatSpansAPause() {
    var gate = UpdateGate()
    #expect(admissions(&gate, updates: 3) == [false, true, true])

    gate.isPaused = true
    #expect(admissions(&gate, updates: 2) == [false, false])

    gate.isPaused = false
    #expect(admissions(&gate, updates: 3) == [false, true, true])
}

@Test func gateRestartsOnRequestOnly() {
    var gate = UpdateGate()
    #expect(admissions(&gate, updates: 2) == [false, true])

    // Setting the same value again is not a resume.
    gate.isPaused = false
    #expect(admissions(&gate, updates: 1) == [true])

    gate.restart()
    #expect(admissions(&gate, updates: 2) == [false, true])
}

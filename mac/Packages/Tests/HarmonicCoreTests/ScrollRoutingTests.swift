import Testing

@testable import HarmonicCore

@Suite("Scrolling the grid (D46)")
struct ScrollRoutingTests {
    @Test("The page scrolls, except over the selected terminal", arguments: [ScrollRouting.Step.began, .wheel, .continued])
    func start(step: ScrollRouting.Step) {
        var other = ScrollRouting(), selected = ScrollRouting(), option = ScrollRouting()
        #expect(other.target(for: step, at: 0, overSelected: false, option: false) == .page)
        #expect(selected.target(for: step, at: 0, overSelected: true, option: false) == .terminal)
        #expect(option.target(for: step, at: 0, overSelected: true, option: true) == .page)
    }

    @Test("A trackpad scroll and its momentum finish where they began, however long they take")
    func latched() {
        var routing = ScrollRouting()
        #expect(routing.target(for: .began, at: 0, overSelected: false, option: false) == .page)
        #expect(routing.target(for: .continued, at: 1, overSelected: true, option: false) == .page)
        #expect(routing.target(for: .continued, at: 5, overSelected: true, option: false) == .page)
        #expect(routing.target(for: .began, at: 5.1, overSelected: true, option: false) == .terminal)
        #expect(routing.target(for: .continued, at: 6, overSelected: false, option: true) == .terminal)
    }

    @Test("Quick wheel clicks are one scroll; a pause or ⌥ starts another")
    func wheel() {
        var routing = ScrollRouting()
        #expect(routing.target(for: .wheel, at: 0, overSelected: false, option: false) == .page)
        #expect(routing.target(for: .wheel, at: 0.2, overSelected: true, option: false) == .page)
        #expect(routing.target(for: .wheel, at: 0.4, overSelected: true, option: false) == .page)
        #expect(routing.target(for: .wheel, at: 1, overSelected: true, option: false) == .terminal)
        #expect(routing.target(for: .wheel, at: 1.1, overSelected: true, option: true) == .page)
    }
}

import Testing
@testable import DisplayKit

private func mode(_ id: Int32, _ w: Int, _ h: Int, scale: Int = 1, hz: Double = 100, usable: Bool = true) -> DisplayMode {
    DisplayMode(id: id, width: w, height: h, pixelWidth: w * scale, pixelHeight: h * scale,
                refreshRate: hz, isDesktopUsable: usable)
}

@Test func selectableDropsDuplicatesAndUnusableModes() {
    let modes = [mode(1, 1280, 720), mode(2, 1280, 720), mode(3, 2560, 1440), mode(4, 640, 480, usable: false)]
    #expect(modes.selectable.map(\.id) == [3, 1])
}

@Test func sizesKeepClosestRefreshRateAndSeparateHiDPI() {
    let modes = [mode(1, 1920, 1080, hz: 100), mode(2, 1920, 1080, hz: 60), mode(3, 1920, 1080, scale: 2)]
    #expect(modes.sizes(hiDPI: false, preferring: 60).map(\.id) == [2])
    #expect(modes.sizes(hiDPI: true, preferring: 60).map(\.id) == [3])
}

@Test func refreshRatesStayAtTheSameSizeAndSharpness() {
    let current = mode(1, 1920, 1080, scale: 2)
    let modes = [current, mode(2, 1920, 1080, scale: 2, hz: 60), mode(3, 1920, 1080, hz: 75)]
    #expect(modes.refreshRates(for: current).map(\.id) == [1, 2])
}

@Test func counterpartKeepsTheDesktopSize() {
    let sharp = mode(1, 1920, 1080, scale: 2)
    let modes = [sharp, mode(2, 1920, 1080, hz: 60), mode(3, 1920, 1080), mode(4, 2560, 1440)]
    #expect(modes.counterpart(of: sharp, hiDPI: false)?.id == 3)
    #expect(modes.counterpart(of: modes[3], hiDPI: true) == nil)
}

@Test func sliderStopsMatchThePanelShape() {
    let modes = [mode(1, 2560, 1440), mode(2, 1920, 1080), mode(3, 1600, 1200), mode(4, 800, 450)]
    #expect(modes.sliderStops(for: modes[0]).map(\.id) == [2, 1])
}

@Test func monitorMessagesMatchTheProtocol() {
    // Reply captured from a BenQ GW2790Q at 25% brightness.
    let reply: [UInt8] = [0x6E, 0x88, 0x02, 0x00, 0x10, 0x00, 0x00, 0x64, 0x00, 0x19, 0xD9]
    #expect(MonitorControl.parse(reply, for: .brightness) == .init(value: 25, maximum: 100))
    #expect(MonitorControl.parse(reply, for: .volume) == nil)
    var damaged = reply
    damaged[9] = 0x20
    #expect(MonitorControl.parse(damaged, for: .brightness) == nil)
    #expect(MonitorControl.writePacket(.brightness, value: 25) == [0x84, 0x03, 0x10, 0x00, 0x19, 0xB1])
}

@Test func levelStepsLandOnMultiplesOfFiveAndStopAtTheEnds() {
    func level(_ value: Int, max: Int = 100) -> MonitorControl.Level { .init(value: value, maximum: max) }
    #expect(level(25).stepped(by: 1) == level(30))
    #expect(level(25).stepped(by: -1) == level(20))
    #expect(level(62).stepped(by: 1) == level(65))
    #expect(level(62).stepped(by: -1) == level(60))
    #expect(level(98).stepped(by: 1) == level(100))
    #expect(level(0).stepped(by: -1) == level(0))
    // Every press must move, all the way up and back down.
    var now = level(0)
    for _ in 0..<20 { now = now.stepped(by: 1) }
    #expect(now == level(100))
    for _ in 0..<20 { now = now.stepped(by: -1) }
    #expect(now == level(0))
}

@Test func monitorDescriptionsArriveInPieces() {
    // "mswhql" from position 32, laid out as a BenQ sends it.
    var reply: [UInt8] = [0x6E, 0x89, 0xE3, 0x00, 0x20] + Array("mswhql".utf8)
    reply.append(reply.reduce(0x50, ^))
    let padded = reply + [UInt8](repeating: 0, count: 38 - reply.count)
    #expect(MonitorControl.parseDescription(padded, from: 32) == Array("mswhql".utf8))
    #expect(MonitorControl.parseDescription(padded, from: 0) == nil)
    // A length that points past the end must be refused, not read.
    var tooLong = padded
    tooLong[1] = 0xFF
    #expect(MonitorControl.parseDescription(tooLong, from: 32) == nil)
    #expect(MonitorControl.descriptionPacket(from: 0x120) == [0x83, 0xF3, 0x01, 0x20, 0x6E ^ 0x51 ^ 0x83 ^ 0xF3 ^ 0x01 ^ 0x20])
}

@Test func choicesComeFromTheMonitorsDescription() {
    let choices = MonitorChoices("(prot(monitor)cmds(01 14 F3)vcp(02 10 14(04 05 08 0B) 16 DC(00 0F 12 27 28 32) DF)mswhql(1))")
    #expect(choices.colorPresets == [4, 5, 8, 11])
    #expect(PictureMode.available(choices.pictureModes, vendor: 0x09D1).map(\.name)
        == ["Standard", "M-book", "User", "Care Mode", "Coding", "ePaper", "Game", "Cinema"])
    #expect(MonitorChoices("(vcp(10 12))").pictureModes.isEmpty)
    #expect(MonitorChoices("").colorPresets.isEmpty)
}

@Test func warmthSurvivesTheMonitorsRounding() {
    for step in -20...20 {
        let warmth = Double(step) / 20, colors = Warmth.colors(for: warmth)
        #expect(abs(Warmth.value(red: (colors.red * 100).rounded() / 100, blue: (colors.blue * 100).rounded() / 100) - warmth) < 0.02)
    }
    #expect(Warmth.colors(for: 1).blue < 1 && Warmth.colors(for: -1).red < 1)
    #expect(Warmth.value(preset: 0) == nil)
}

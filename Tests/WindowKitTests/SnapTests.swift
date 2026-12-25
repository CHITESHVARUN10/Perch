import CoreGraphics
import Testing
@testable import WindowKit

private let area = CGRect(x: 0, y: 30, width: 1920, height: 1050)
private let window = CGRect(x: 400, y: 300, width: 800, height: 600)

@Test func piecesFillTheDisplayWithoutGapsOrOverlap() {
    let groups: [[SnapAction]] = [
        [.leftHalf, .rightHalf], [.topHalf, .bottomHalf], [.topLeft, .topRight, .bottomLeft, .bottomRight],
        [.firstThird, .centerThird, .lastThird], [.firstTwoThirds, .lastThird], [.firstThird, .lastTwoThirds],
    ]
    for area in [area, CGRect(x: -1367, y: 25, width: 1367, height: 743), CGRect(x: 0, y: 25, width: 1080, height: 1895)] {
        for group in groups {
            let pieces = group.compactMap { $0.frame(for: window, in: area) }
            #expect(pieces.reduce(0) { $0 + $1.width * $1.height } == area.width * area.height)
            #expect(pieces.reduce(CGRect.null) { $0.union($1) } == area)
        }
    }
}

@Test func thirdsStackOnTallDisplays() {
    let tall = CGRect(x: 0, y: 0, width: 900, height: 1500)
    #expect(SnapAction.firstThird.frame(for: window, in: tall) == CGRect(x: 0, y: 0, width: 900, height: 500))
}

@Test func centerKeepsSizeAndHeightKeepsWidth() {
    #expect(SnapAction.center.frame(for: window, in: area) == CGRect(x: 560, y: 255, width: 800, height: 600))
    #expect(SnapAction.maximizeHeight.frame(for: window, in: area) == CGRect(x: 400, y: 30, width: 800, height: 1050))
}

@Test func resizingKeepsTouchingEdgesInPlace() {
    #expect(SnapAction.larger.frame(for: window, in: area) == CGRect(x: 385, y: 285, width: 830, height: 630))
    let left = SnapAction.leftHalf.frame(for: window, in: area)!
    #expect(SnapAction.larger.frame(for: left, in: area) == CGRect(x: 0, y: 30, width: 990, height: 1050))
    let right = SnapAction.rightHalf.frame(for: window, in: area)!
    #expect(SnapAction.smaller.frame(for: right, in: area) == CGRect(x: 990, y: 30, width: 930, height: 1050))
    #expect(SnapAction.smaller.frame(for: area, in: area) == CGRect(x: 15, y: 45, width: 1890, height: 1020))
    #expect(SnapAction.larger.frame(for: area, in: area) == area)
    let small = CGRect(x: 500, y: 500, width: 490, height: 300)
    #expect(SnapAction.smaller.frame(for: small, in: area) == small)
}

@Test func dragZones() {
    let screen = CGRect(x: 0, y: 0, width: 1920, height: 1080)
    func action(_ x: CGFloat, _ y: CGFloat, _ previous: SnapAction? = nil) -> SnapAction? {
        SnapZone.action(at: CGPoint(x: x, y: y), in: screen, previous: previous)
    }
    #expect(action(960, 540) == nil)
    #expect(action(0, 540) == .leftHalf)
    #expect(action(1919, 540) == .rightHalf)
    #expect(action(960, 0) == .maximize)
    #expect(action(0, 0) == .topLeft)
    #expect(action(1919, 1079) == .bottomRight)
    #expect(action(0, 100) == .topHalf)
    #expect(action(1919, 1000) == .bottomHalf)
    #expect(action(300, 1079) == .firstThird)
    #expect(action(960, 1079) == .centerThird)
    #expect(action(960, 1079, .firstThird) == .firstTwoThirds)
    #expect(action(960, 1079, .lastThird) == .lastTwoThirds)
    #expect(action(2500, 540) == nil)
}

@Test func snappedWindowsComeForwardTogether() {
    let screen = CGRect(x: 0, y: 0, width: 1000, height: 1000)
    func window(_ id: CGWindowID, _ action: SnapAction?, _ tiled: Int?) -> WindowGroup.Window {
        .init(id: id, frame: action?.frame(for: .zero, in: screen) ?? CGRect(x: 100, y: 100, width: 800, height: 800), tiled: tiled)
    }
    let left = window(1, .leftHalf, 1), top = window(2, .topRight, 2), bottom = window(3, .bottomRight, 3)
    let loose = window(9, nil, nil)
    #expect(Set(WindowGroup.coveredNeighbors(of: 1, in: [left, loose, top, bottom])) == [2, 3])
    // Nothing covers them, so nothing should move.
    #expect(WindowGroup.coveredNeighbors(of: 1, in: [left, top, bottom, loose]) == [])
    #expect(WindowGroup.coveredNeighbors(of: 9, in: [loose, left, top]) == [])
    // An older tile under the current layout stays where it is.
    let old = window(4, .rightHalf, 0)
    #expect(Set(WindowGroup.coveredNeighbors(of: 1, in: [left, loose, top, bottom, old])) == [2, 3])
}

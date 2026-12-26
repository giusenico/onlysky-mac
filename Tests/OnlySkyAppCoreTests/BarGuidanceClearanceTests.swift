// In Guida the bar never sits over the mark: while a mark is up, the bar keeps 12 pt from the point's
// 44 pt square, OnlySky's cursor beside it and the note bubble. It keeps its bottom-centre place when that
// is clear; otherwise it goes to the top of its screen, below the menu bar (centre, the side away from the
// mark, the other side), so the mark's whole band stays free (Kit gives a point, not the control's extent);
// only when the top row is taken too, along the bottom row (the side away, the other side); if nothing is
// clear it is off screen while the mark is up. It comes back when the mark goes. With several displays it is
// on the mark's one while a mark is up, and back on its usual one after.
import CoreGraphics
import Foundation
import OnlySkyContract
import OnlySkyKit
import Testing
@testable import OnlySkyAppCore

/// Screens in AppKit coordinates (bottom-left origin, main screen at 0,0, 900 pt tall).
private enum Desk {
    static let mainHeight: CGFloat = 900
    struct Screen {
        let frame: CGRect
        let visible: CGRect
        var topLeft: CGRect { ScreenGeometry.topLeftRect(fromAppKit: frame, mainScreenHeight: Desk.mainHeight) }
    }
    static let screens = [
        // Main: menu bar 25, Dock 70.
        Screen(frame: CGRect(x: 0, y: 0, width: 1440, height: 900), visible: CGRect(x: 0, y: 70, width: 1440, height: 805)),
        // Right of it, lower: its own menu bar.
        Screen(frame: CGRect(x: 1440, y: -180, width: 1920, height: 1080), visible: CGRect(x: 1440, y: -180, width: 1920, height: 1055)),
        // Above the main one, shifted left.
        Screen(frame: CGRect(x: -300, y: 900, width: 1280, height: 800), visible: CGRect(x: -300, y: 900, width: 1280, height: 775)),
        // A small one far right.
        Screen(frame: CGRect(x: 3360, y: 0, width: 1024, height: 768), visible: CGRect(x: 3360, y: 0, width: 1024, height: 743)),
    ]
    static var topLeftScreens: [CGRect] { screens.map(\.topLeft) }
    static let barSizes = [CGSize(width: 300, height: 44), CGSize(width: 520, height: 96), CGSize(width: 640, height: 230)]
}

/// The distance between two rects (0 when they touch or overlap).
private func gap(_ a: CGRect, _ b: CGRect) -> CGFloat {
    let dx = max(b.minX - a.maxX, a.minX - b.maxX, 0)
    let dy = max(b.minY - a.maxY, a.minY - b.maxY, 0)
    return max(dx, dy)
}

@Suite("Bar: out of the way of Guida's mark")
struct BarMarkPlacementTests {
    private func frames(_ mark: GuidanceMark) -> [CGRect] { BarModel.frames(of: mark) }

    @Test("No mark: bottom centre, as always")
    func noMark() {
        let screen = Desk.screens[0]
        for size in Desk.barSizes {
            let placement = BarGeometry.placement(size: size, visibleFrame: screen.visible, avoid: [], mainScreenHeight: Desk.mainHeight)
            #expect(placement == BarPlacement(frame: BarGeometry.frame(size: size, visibleFrame: screen.visible), slot: .bottomCentre))
        }
    }

    @Test("A mark where the bar sits: the bar goes to the top of its screen, below the menu bar, centred")
    func toTop() throws {
        let screen = Desk.screens[0]
        for size in Desk.barSizes {
            let home = BarGeometry.frame(size: size, visibleFrame: screen.visible)
            let homeTopLeft = ScreenGeometry.topLeftRect(fromAppKit: home, mainScreenHeight: Desk.mainHeight)
            for x in [homeTopLeft.minX + 10, homeTopLeft.midX, homeTopLeft.maxX - 10] {
                let mark = GuidanceGeometry.mark(point: CGPoint(x: x, y: homeTopLeft.midY), bubbleSize: CGSize(width: 120, height: 34), screens: Desk.topLeftScreens)
                let placement = try #require(BarGeometry.placement(size: size, visibleFrame: screen.visible, avoid: frames(mark), mainScreenHeight: Desk.mainHeight))
                #expect(placement.slot == .topCentre)
                #expect(placement.frame == CGRect(x: home.minX, y: screen.visible.maxY - BarGeometry.topMargin - size.height, width: size.width, height: size.height))
            }
        }
    }

    // Synthetic frames (top-left), on the main screen (visible 0…1440 × AppKit 70…875).
    private let size = CGSize(width: 300, height: 44)
    private func topLeft(appKit rect: CGRect) -> CGRect { ScreenGeometry.topLeftRect(fromAppKit: rect, mainScreenHeight: Desk.mainHeight) }
    /// Blocks the bar's home, left or right of the screen's centre.
    private func atHome(left: Bool) -> CGRect { topLeft(appKit: CGRect(x: left ? 600 : 790, y: 150, width: 50, height: 20)) }
    /// Blocks the top centre, left or right of the screen's centre.
    private func atTopCentre(left: Bool) -> CGRect { topLeft(appKit: CGRect(x: left ? 600 : 790, y: 820, width: 50, height: 20)) }
    private var wholeTopRow: CGRect { topLeft(appKit: CGRect(x: 0, y: 820, width: 1440, height: 20)) }

    private func slot(_ avoid: [CGRect]) -> BarSlot? {
        BarGeometry.placement(size: size, visibleFrame: Desk.screens[0].visible, avoid: avoid, mainScreenHeight: Desk.mainHeight)?.slot
    }

    @Test("The top centre is taken too: the top row's side away from the mark, then the other")
    func topSides() {
        #expect(slot([atHome(left: true), atTopCentre(left: true)]) == .topTrailing)
        #expect(slot([atHome(left: false), atTopCentre(left: false)]) == .topLeading)
        // The side away taken as well: the other one.
        let rightTop = topLeft(appKit: CGRect(x: 1200, y: 820, width: 50, height: 20))
        #expect(slot([atHome(left: true), atTopCentre(left: true), rightTop]) == .topLeading)
        let visible = Desk.screens[0].visible
        let leading = BarGeometry.placement(size: size, visibleFrame: visible, avoid: [atHome(left: false), atTopCentre(left: false)], mainScreenHeight: Desk.mainHeight)
        #expect(leading?.frame == CGRect(x: visible.minX + BarGeometry.sideMargin, y: visible.maxY - BarGeometry.topMargin - size.height, width: size.width, height: size.height))
    }

    @Test("The whole top row is taken: along the bottom row, the side away from the mark first")
    func bottomSides() throws {
        #expect(slot([atHome(left: true), wholeTopRow]) == .bottomTrailing)
        #expect(slot([atHome(left: false), wholeTopRow]) == .bottomLeading)
        let visible = Desk.screens[0].visible
        let placement = try #require(BarGeometry.placement(size: size, visibleFrame: visible, avoid: [atHome(left: true), wholeTopRow], mainScreenHeight: Desk.mainHeight))
        #expect(placement.frame == CGRect(x: visible.maxX - BarGeometry.sideMargin - size.width, y: visible.minY + BarGeometry.bottomMargin, width: size.width, height: size.height))
    }

    @Test("The bottom row is full (a small screen, a wide bar): the top row, below the menu bar")
    func topRow() throws {
        let screen = Desk.screens[3]
        let size = CGSize(width: 640, height: 120)
        let home = ScreenGeometry.topLeftRect(fromAppKit: BarGeometry.frame(size: size, visibleFrame: screen.visible), mainScreenHeight: Desk.mainHeight)
        let mark = GuidanceGeometry.mark(point: CGPoint(x: home.midX, y: home.midY), bubbleSize: CGSize(width: 260, height: 50), screens: Desk.topLeftScreens)
        let placement = try #require(BarGeometry.placement(size: size, visibleFrame: screen.visible, avoid: frames(mark), mainScreenHeight: Desk.mainHeight))
        #expect(placement.slot == .topCentre)
        #expect(placement.frame.maxY == screen.visible.maxY - BarGeometry.topMargin)
        #expect(placement.frame.midX == screen.visible.midX)
    }

    @Test("Nowhere clear on the screen: no place (the bar is off screen while the mark is up)")
    func nowhere() {
        let visible = CGRect(x: 0, y: 0, width: 700, height: 300)
        let size = CGSize(width: 640, height: 120)
        // One frame across the whole middle of the screen: both rows touch it.
        let avoid = [ScreenGeometry.topLeftRect(fromAppKit: CGRect(x: 0, y: 100, width: 700, height: 100), mainScreenHeight: Desk.mainHeight)]
        #expect(BarGeometry.placement(size: size, visibleFrame: visible, avoid: avoid, mainScreenHeight: Desk.mainHeight) == nil)
    }

    @Test("Every screen, a grid of marks (bottom centre included), every bar size, short and long notes: never within 12 pt")
    func grid() throws {
        let notes = [GuidanceBubbleLayout.size(for: "Clicca qui"), GuidanceBubbleLayout.size(for: GuidanceText.note(String(repeating: "Impostazioni ", count: 8)) ?? "")]
        var checked = 0
        var moved = 0
        var movedAtBottomCentre = 0
        for markScreen in Desk.screens {
            let area = markScreen.topLeft
            var points: [CGPoint] = []
            for i in 0...8 {
                for j in 0...8 {
                    points.append(CGPoint(x: area.minX + 4 + (area.width - 8) * CGFloat(i) / 8, y: area.minY + 4 + (area.height - 8) * CGFloat(j) / 8))
                }
            }
            // The bar's own bottom-centre place on this screen, for each size: its middle, its edges, either side.
            var bottomCentre: [CGPoint] = []
            for size in Desk.barSizes {
                let home = ScreenGeometry.topLeftRect(fromAppKit: BarGeometry.frame(size: size, visibleFrame: markScreen.visible), mainScreenHeight: Desk.mainHeight)
                for x in [home.midX - 150, home.midX, home.midX + 150] {
                    for y in [home.minY + 2, home.midY, home.maxY - 2] { bottomCentre.append(CGPoint(x: x, y: y)) }
                }
            }
            for point in points + bottomCentre {
                for note in notes {
                    let mark = GuidanceGeometry.mark(point: point, bubbleSize: note, screens: Desk.topLeftScreens)
                    let avoid = frames(mark)
                    for barScreen in Desk.screens {
                        for size in Desk.barSizes {
                            let placement = try #require(
                                BarGeometry.placement(size: size, visibleFrame: barScreen.visible, avoid: avoid, mainScreenHeight: Desk.mainHeight),
                                "\(point) \(size)"
                            )
                            #expect(barScreen.visible.contains(placement.frame))
                            let bar = ScreenGeometry.topLeftRect(fromAppKit: placement.frame, mainScreenHeight: Desk.mainHeight)
                            for frame in avoid {
                                #expect(gap(bar, frame) >= BarGeometry.keepOutMargin, "\(point) \(size) \(placement.slot)")
                            }
                            // It moves only when its home is not clear.
                            let home = ScreenGeometry.topLeftRect(fromAppKit: BarGeometry.frame(size: size, visibleFrame: barScreen.visible), mainScreenHeight: Desk.mainHeight)
                            let homeClear = avoid.allSatisfy { gap(home, $0) >= BarGeometry.keepOutMargin }
                            #expect((placement.slot == .bottomCentre) == homeClear)
                            if !homeClear {
                                moved += 1
                                if bottomCentre.contains(point), barScreen.frame == markScreen.frame { movedAtBottomCentre += 1 }
                            }
                            checked += 1
                        }
                    }
                }
            }
        }
        #expect(checked == 4 * (81 + 27) * 2 * 4 * 3)
        #expect(moved > 0)
        // Every bottom-centre mark makes the bar on its own screen move, for at least the sizes it touches.
        #expect(movedAtBottomCentre >= 4 * 27 * 2)
    }
}

@Suite("Bar: on the mark's screen while a mark is up")
struct BarMarkScreenTests {
    private let frames = Desk.screens.map(\.frame)

    private func index(point: CGPoint?, usual: Int?) -> Int? {
        let avoid = point.map { BarModel.frames(of: GuidanceGeometry.mark(point: $0, bubbleSize: CGSize(width: 180, height: 34), screens: Desk.topLeftScreens)) } ?? []
        return BarGeometry.screenIndex(usual: usual, avoid: avoid, screens: frames, mainScreenHeight: Desk.mainHeight)
    }

    @Test("No mark: the usual screen; a mark on any screen: that one, whatever the usual one is; the mark gone: the usual one again")
    func followsTheMark() {
        for usual in Desk.screens.indices {
            #expect(index(point: nil, usual: usual) == usual)
            for (marked, screen) in Desk.screens.enumerated() {
                #expect(index(point: CGPoint(x: screen.topLeft.midX, y: screen.topLeft.midY), usual: usual) == marked)
                // Its corners and edges too, where the square, the cursor or the bubble reach the next display.
                for x in [screen.topLeft.minX + 1, screen.topLeft.maxX - 1] {
                    for y in [screen.topLeft.minY + 1, screen.topLeft.maxY - 1] {
                        #expect(index(point: CGPoint(x: x, y: y), usual: usual) == marked, "\(x) \(y)")
                    }
                }
            }
            #expect(index(point: nil, usual: usual) == usual)
        }
    }

    @Test("A point on no screen: the nearest one, as the mark itself; no usual screen and no mark: none; no screens: none")
    func edges() {
        #expect(index(point: CGPoint(x: 5000, y: 400), usual: 0) == 3)
        #expect(index(point: nil, usual: nil) == nil)
        #expect(index(point: CGPoint(x: 100, y: 100), usual: nil) == 0)
        let square = [CGRect(x: 10, y: 10, width: 44, height: 44)]
        #expect(BarGeometry.screenIndex(usual: nil, avoid: square, screens: [], mainScreenHeight: Desk.mainHeight) == nil)
        // A usual screen that has been unplugged.
        #expect(BarGeometry.screenIndex(usual: 7, avoid: [], screens: frames, mainScreenHeight: Desk.mainHeight) == nil)
    }

    @Test("No mark, but OnlySky acted on another screen in this turn: the bar is there; a mark still comes first")
    func followsTheWork() {
        for (worked, screen) in Desk.screens.enumerated() {
            let recent = CGRect(x: screen.topLeft.midX - 40, y: screen.topLeft.midY - 15, width: 80, height: 30)
            func index(_ avoid: [CGRect], usual: Int?) -> Int? {
                BarGeometry.screenIndex(usual: usual, avoid: avoid, recent: recent, screens: frames, mainScreenHeight: Desk.mainHeight)
            }
            for usual in [nil] + Desk.screens.indices.map(Optional.some) { #expect(index([], usual: usual) == worked) }
            #expect(index([CGRect(x: 10, y: 10, width: 44, height: 44)], usual: 1) == 0)
        }
        // Where it acted is no longer a screen: the usual one, not the nearest.
        let gone = CGRect(x: 9_000, y: 9_000, width: 80, height: 30)
        #expect(BarGeometry.screenIndex(usual: 1, avoid: [], recent: gone, screens: frames, mainScreenHeight: Desk.mainHeight) == 1)
    }

    @Test("There the usual rule applies: bottom centre when clear, else the first clear place, inside that screen")
    func placedThere() throws {
        let size = Desk.barSizes[1]
        for screen in Desk.screens {
            let home = ScreenGeometry.topLeftRect(fromAppKit: BarGeometry.frame(size: size, visibleFrame: screen.visible), mainScreenHeight: Desk.mainHeight)
            for (point, atHome) in [(CGPoint(x: home.midX, y: home.midY), false), (CGPoint(x: home.midX, y: screen.topLeft.minY + 200), true)] {
                let mark = GuidanceGeometry.mark(point: point, bubbleSize: CGSize(width: 180, height: 34), screens: Desk.topLeftScreens)
                let avoid = BarModel.frames(of: mark)
                let index = try #require(BarGeometry.screenIndex(usual: 0, avoid: avoid, screens: frames, mainScreenHeight: Desk.mainHeight))
                let placement = try #require(BarGeometry.placement(
                    size: size, visibleFrame: Desk.screens[index].visible, avoid: avoid, mainScreenHeight: Desk.mainHeight
                ))
                #expect(screen.visible.contains(placement.frame))
                #expect(placement.slot == (atHome ? .bottomCentre : .topCentre))
            }
        }
    }
}

@MainActor
@Suite("Bar: following Guida's mark")
struct BarFollowsMarkTests {
    static let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    static let bubble = CGSize(width: 180, height: 34)

    private func rig() -> (BarModel, GuidanceModel, CursorModel, ManualScheduler) {
        let scheduler = ManualScheduler()
        let cursor = CursorModel(scheduler: scheduler)
        cursor.mode = .dryRun
        cursor.screens = [Self.screen]
        let guidance = GuidanceModel(cursor: cursor, bubbleSize: { _ in Self.bubble })
        let bar = BarModel(scheduler: scheduler)
        bar.follow(guidance)
        bar.continuousListening = true
        return (bar, guidance, cursor, scheduler)
    }

    @Test("A point: the bar avoids the square, the cursor and the bubble (it moves; it does not hide)")
    func avoids() {
        let (bar, guidance, _, _) = rig()
        #expect(bar.display?.avoid == [])
        let point = CGPoint(x: 720, y: 780)
        guidance.apply(.guidancePoint(point: point, note: "Clicca qui"))
        let mark = GuidanceGeometry.mark(point: point, bubbleSize: Self.bubble, screens: [Self.screen])
        #expect(bar.display?.avoid == [mark.square, mark.cursor.frame, mark.bubble])
        #expect(bar.display?.keepOut == [])
        bar.apply(.guidancePoint(point: point, note: "Clicca qui"))
        bar.apply(.guidanceWaiting(true))
        #expect(bar.display?.content.mark == .yourTurn)
        #expect(bar.display?.avoid.count == 3)
    }

    @Test("A new point moves the frames; no note: no bubble frame")
    func replaced() {
        let (bar, guidance, _, _) = rig()
        guidance.apply(.guidancePoint(point: CGPoint(x: 300, y: 300), note: "Uno"))
        let point = CGPoint(x: 900, y: 600)
        guidance.apply(.guidancePoint(point: point, note: " "))
        let mark = GuidanceGeometry.mark(point: point, bubbleSize: .zero, screens: [Self.screen])
        #expect(bar.display?.avoid == [mark.square, mark.cursor.frame])
    }

    @Test("The mark goes (cleared, Esc, rebuild): the bar comes back to its place")
    func comesBack() {
        let ends: [(GuidanceModel) -> Void] = [
            { $0.apply(.guidanceCleared) },
            { $0.apply(.escapePressed) },
            { $0.reset() },
        ]
        for end in ends {
            let (bar, guidance, _, _) = rig()
            guidance.apply(.guidancePoint(point: CGPoint(x: 720, y: 780), note: "Qui"))
            #expect(bar.display?.avoid.isEmpty == false)
            end(guidance)
            #expect(bar.display?.avoid == [])
        }
    }

    @Test("Without a guide to follow nothing is avoided")
    func unfollowed() {
        let bar = BarModel(scheduler: ManualScheduler())
        bar.continuousListening = true
        #expect(bar.display?.avoid == [])
        let mark = GuidanceGeometry.mark(point: CGPoint(x: 10, y: 10), bubbleSize: .zero, screens: [Self.screen])
        bar.setGuidanceMark(mark)
        #expect(bar.display?.avoid == [mark.square, mark.cursor.frame])
        bar.setGuidanceMark(nil)
        #expect(bar.display?.avoid == [])
    }
}

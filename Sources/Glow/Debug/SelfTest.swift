#if DEBUG
import AppKit
import Foundation
import SwiftUI

/// Lightweight test runner (XCTest isn't available without Xcode).
///   swift build && .build/debug/Glow --selftest
@MainActor
enum SelfTest {
    private static var passed = 0
    private static var failures: [String] = []

    private static func check(_ condition: @autoclosure () -> Bool, _ message: String,
                              line: Int = #line) {
        if condition() { passed += 1 } else { failures.append("line \(line): \(message)") }
    }

    static func run() async -> Int32 {
        colorTests()
        paletteTests()
        decodingTests()
        demoModelTests()
        menuTests()
        formatTests()
        keyStoreTests()
        arrangeTests()
        releaseNotesTests()
        updaterTests()
        trustTests()
        networkTests()
        await MockBridgeTests.run()

        print("Self-test: \(passed) passed, \(failures.count) failed")
        failures.forEach { print("  FAIL \($0)") }
        return failures.isEmpty ? 0 : 1
    }

    static func expect(_ condition: Bool, _ message: String, line: Int = #line) {
        check(condition, message, line: line)
    }

    // MARK: Local network check

    private static func networkTests() {
        let home = [LocalNetwork.subnet("192.168.1.30/24")!]
        let other = [LocalNetwork.subnet("192.168.50.167/24")!]
        check(LocalNetwork.verdict(for: "192.168.1.20", subnets: home) == .sameNetwork, "bridge on the Mac's /24")
        check(LocalNetwork.verdict(for: "192.168.1.20", subnets: other) == .differentNetwork, "Mac on another /24 (the Oct 22 case)")
        check(LocalNetwork.verdict(for: "192.168.1.20", subnets: other + home) == .sameNetwork, "any matching interface counts")
        check(LocalNetwork.verdict(for: "192.168.1.20", subnets: []) == .noNetwork, "no network at all")
        check(LocalNetwork.verdict(for: "fe80::1", subnets: home) == .unknown, "IPv6 bridge address: can't tell")
        check(LocalNetwork.verdict(for: "bridge.local", subnets: home) == .unknown, "host name: can't tell")
        check(LocalNetwork.verdict(for: "10.0.5.9", subnets: [LocalNetwork.subnet("10.0.0.2/16")!]) == .sameNetwork, "wider mask")
        check(LocalNetwork.verdict(for: "10.1.5.9", subnets: [LocalNetwork.subnet("10.0.0.2/16")!]) == .differentNetwork, "outside a /16")
        check(LocalNetwork.subnet("192.168.1.1/33") == nil && LocalNetwork.subnet("nope/24") == nil, "bad CIDR rejected")
        check(LocalNetwork.subnets().allSatisfy { $0.mask != 0 || $0.address != 0 }, "real interfaces read without crashing")
        check(LocalNetwork.subnets().allSatisfy { $0.address >> 16 != 0xA9FE }, "self-assigned 169.254 addresses don't count as a network")
    }

    // MARK: Colors & contrast

    private static func colorTests() {
        let ink = HueColor.RGB.ink
        var tints: [(String, HueColor.RGB)] = ColorPalette.colors.map { ($0.name, $0.rgb) }
        tints += [153, 200, 250, 300, 370, 454, 500].map { ("mirek \($0)", HueColor.fromMirek($0)) }
        tints.append(("default warm", HueColor.defaultWarm))

        for (name, tint) in tints {
            let start = tint.readableBehindInk()
            let end = tint.mixed(with: .white, 0.45).readableBehindInk()
            let unlit = end.mixed(with: .slate, 0.38).readableBehindInk()
            for (part, bg) in [("fill start", start), ("fill end", end), ("unlit", unlit)] {
                check(ink.contrast(with: bg) >= 4.5, "\(name) \(part): name contrast \(ink.contrast(with: bg))")
                let secondary = bg.mixed(with: ink, 0.72)
                check(secondary.contrast(with: bg) >= 4.5,
                      "\(name) \(part): % contrast \(secondary.contrast(with: bg))")
            }
        }

        // xy round trip keeps the color (compared after normalizing to peak 1).
        for swatch in ColorPalette.colors {
            let back = HueColor.fromXY(x: swatch.xy.x, y: swatch.xy.y)
            let peak = max(swatch.rgb.r, swatch.rgb.g, swatch.rgb.b)
            let diff = max(abs(back.r - swatch.rgb.r / peak), abs(back.g - swatch.rgb.g / peak),
                           abs(back.b - swatch.rgb.b / peak))
            check(diff < 0.08, "\(swatch.name) xy round trip off by \(diff)")
        }

        let cool = HueColor.fromMirek(153)
        check(cool.r > 0.95 && cool.g > 0.95 && cool.b > 0.95, "6500K should be near white: \(cool)")
        let candle = HueColor.fromMirek(500)
        check(candle.r == 1 && candle.b < 0.45, "2000K should be orange: \(candle)")
        check(HueColor.fromXY(x: 0.3, y: 0) == HueColor.defaultWarm, "y=0 must not crash / divide by zero")
    }

    // MARK: Palette

    private static func paletteTests() {
        check(ColorPalette.colors.count == 16, "16 colors")
        check(Set(ColorPalette.colors.map(\.id)).count == 16, "color ids unique")

        for swatch in ColorPalette.colors {
            var lamp = demoLamp(capability: .color(whites: 153...500))
            lamp.xy = swatch.xy
            check(ColorPalette.selectedColor(for: lamp) == swatch,
                  "\(swatch.name) should select itself, got \(ColorPalette.selectedColor(for: lamp)?.name ?? "nil")")
        }
        var whiteLamp = demoLamp(capability: .whites(153...454))
        for white in ColorPalette.whites {
            whiteLamp.mirek = white.mirek
            check(ColorPalette.selectedWhite(for: whiteLamp)?.id == white.id, "\(white.name) should select itself")
        }
        whiteLamp.mirek = nil
        check(ColorPalette.selectedWhite(for: whiteLamp) == nil, "no mirek → no white selected")

        let clamped = ColorPalette.whites(for: 200...400)
        check(clamped.allSatisfy { (200...400).contains($0.mirek) || abs($0.mirek - 200) <= 1 || abs($0.mirek - 400) <= 1 },
              "whites clamp to lamp range: \(clamped.map(\.mirek))")
    }

    // MARK: Decoding real bridge payloads

    private static func decodingTests() {
        let lights = """
        {"errors":[],"data":[
         {"id":"c1","type":"light","owner":{"rid":"d1","rtype":"device"},"metadata":{"name":"Corner","archetype":"sultan_bulb"},
          "on":{"on":true},"dimming":{"brightness":40.5,"min_dim_level":0.2},
          "color_temperature":{"mirek":null,"mirek_valid":false,"mirek_schema":{"mirek_minimum":153,"mirek_maximum":500}},
          "color":{"xy":{"x":0.22,"y":0.12},"gamut":{"red":{"x":0.68,"y":0.31},"green":{"x":0.17,"y":0.7},"blue":{"x":0.15,"y":0.06}},"gamut_type":"C"},
          "mode":"normal"},
         {"id":"a1","type":"light","owner":{"rid":"d2","rtype":"device"},"metadata":{"name":"Floor","archetype":"floor_shade"},
          "on":{"on":false},"dimming":{"brightness":70.0},
          "color_temperature":{"mirek":370,"mirek_valid":true,"mirek_schema":{"mirek_minimum":153,"mirek_maximum":454}},
          "mode":"normal"},
         {"id":"w1","type":"light","owner":{"rid":"d3","rtype":"device"},"metadata":{"name":"Hallway","archetype":"classic_bulb"},
          "on":{"on":true},"dimming":{"brightness":25.0},"mode":"normal"}
        ]}
        """
        do {
            let decoded = try JSONDecoder().decode(HueResponse<HueLightResource>.self, from: Data(lights.utf8)).data
            check(decoded.count == 3, "3 lights decoded")
            let caps = decoded.map(AppModel.capability(of:))
            check(caps[0] == .color(whites: 153...500), "color lamp capability: \(caps[0])")
            check(caps[1] == .whites(153...454), "ambiance capability: \(caps[1])")
            check(caps[2] == .single, "white-only capability: \(caps[2])")
            check(decoded[0].dimming?.brightness == 40.5, "brightness decoded")
            check(decoded.map(\.metadata.archetype) == ["sultan_bulb", "floor_shade", "classic_bulb"], "lamp types decoded")
            let bare = try JSONDecoder().decode(HueLightResource.Metadata.self, from: Data(#"{"name":"Old"}"#.utf8))
            check(bare.archetype == nil && bare.name == "Old", "a lamp without a type still decodes")
            let odd = try JSONDecoder().decode(HueLightResource.Metadata.self, from: Data(#"{"name":"Odd","archetype":7}"#.utf8))
            check(odd.archetype == nil, "a lamp type that isn't text is ignored")
        } catch {
            check(false, "light decoding threw \(error)")
        }

        let rooms = """
        {"errors":[],"data":[{"id":"r1","type":"room","metadata":{"name":"Living Room","archetype":"living_room"},
          "children":[{"rid":"d1","rtype":"device"},{"rid":"d2","rtype":"device"}],
          "services":[{"rid":"g1","rtype":"grouped_light"}]}]}
        """
        let decodedRooms = try? JSONDecoder().decode(HueResponse<HueRoomResource>.self, from: Data(rooms.utf8)).data
        check(decodedRooms?.first?.children.count == 2, "room children decoded")

        let events = """
        [{"creationtime":"2026-10-19T10:00:00Z","data":[
          {"id":"c1","id_v1":"/lights/3","on":{"on":false},"owner":{"rid":"d1","rtype":"device"},"type":"light"},
          {"id":"z1","owner":{"rid":"d3","rtype":"device"},"status":"connectivity_issue","type":"zigbee_connectivity"},
          {"id":"c1","dimming":{"brightness":12.0},"type":"light"}],
          "id":"e1","type":"update"}]
        """
        do {
            let batch = try JSONDecoder().decode([HueEvent].self, from: Data(events.utf8))
            check(batch.first?.data.count == 3, "event items decoded")
            check(batch.first?.data[1].status == "connectivity_issue", "connectivity status decoded")
        } catch {
            check(false, "event decoding threw \(error)")
        }
    }

    // MARK: Demo model behaviour

    private static func demoModelTests() {
        let model = AppModel(demo: true)
        check(model.isPaired && model.connection == .live, "demo is paired and live")
        check(model.visibleLampCount == 13, "13 demo lamps, got \(model.visibleLampCount)")
        check(model.onCount == 5, "5 lamps on, got \(model.onCount)")
        check(model.sections.map(\.title) == ["Bedroom", "Living Room", "Office", "Other"],
              "sections: \(model.sections.map(\.title))")
        check(model.sections.last?.lamps.map(\.hueName) == ["Balcony", "Hallway", "Kitchen"], "Other sorted")

        let ceiling = model.lamps["2"]!          // living room, off, ambiance
        model.toggle(ceiling)
        check(model.lamps["2"]!.isOn, "toggle turns on")
        model.toggle(model.lamps["2"]!)
        check(!model.lamps["2"]!.isOn, "toggle turns off")

        model.setBrightness(ceiling, to: 55)
        check(model.lamps["2"]!.isOn && model.lamps["2"]!.brightness == 55, "drag sets 55% and turns on")
        model.setBrightness(model.lamps["2"]!, to: 0)
        check(!model.lamps["2"]!.isOn, "drag to 0 turns off")
        check(model.lamps["2"]!.brightness == 55, "off keeps last brightness")
        model.setBrightness(model.lamps["2"]!, to: 140)
        check(model.lamps["2"]!.brightness == 100, "brightness clamps at 100")

        let balcony = model.lamps["13"]!         // unreachable
        model.toggle(balcony)
        model.setBrightness(balcony, to: 50)
        check(!model.lamps["13"]!.isOn, "unreachable lamp ignores commands")

        let blue = ColorPalette.colors.first { $0.name == "Blue" }!
        model.setColor(model.lamps["1"]!, blue)    // Floor is ambiance
        check(model.lamps["1"]!.mirek == 370, "ambiance lamp ignores colors")
        model.setColor(model.lamps["3"]!, blue)    // Corner is color
        check(model.lamps["3"]!.mirek == nil && ColorPalette.selectedColor(for: model.lamps["3"]!) == blue,
              "color lamp takes the color")
        let warm = ColorPalette.whites[0]
        model.setWhite(model.lamps["3"]!, warm)
        check(model.lamps["3"]!.mirek == warm.mirek, "color lamp takes a white")
        model.setWhite(model.lamps["11"]!, warm)   // Hallway is single
        check(model.lamps["11"]!.mirek == nil, "single-color lamp ignores whites")
        model.setColor(model.lamps["6"]!, blue)    // Shelf: off color lamp
        check(model.lamps["6"]!.isOn, "picking a color turns the lamp on")

        let desk = model.lamps["5"]!
        model.rename(desk, to: "  Work Lamp ")
        check(model.displayName(desk) == "Work Lamp", "rename trims")
        model.rename(desk, to: "")
        check(model.displayName(desk) == "Desk", "empty rename restores Hue name")

        model.hide(desk)
        check(model.visibleLampCount == 12 && !model.sections.flatMap(\.lamps).contains { $0.id == "5" },
              "hidden lamp leaves the list")
        model.unhideAll()
        check(model.visibleLampCount == 13, "unhide brings it back")

        model.scheduleAllOff(minutes: 5)
        if let date = model.timerFireDate {
            check(abs(date.timeIntervalSinceNow - 300) < 2, "timer ~5 min")
        } else {
            check(false, "timer set")
        }
        model.cancelTimer()
        check(model.timerFireDate == nil, "timer cancelled")

        // The All off button: first click starts, second stops, third starts from the full time again.
        check(model.allOffMinutes == 5, "All off waits 5 minutes unless changed")
        model.toggleAllOff()
        check(abs((model.timerFireDate?.timeIntervalSinceNow ?? 0) - 300) < 2, "first click starts 5 minutes")
        model.toggleAllOff()
        check(model.timerFireDate == nil && model.onCount > 0, "second click stops, lamps stay on")
        model.setAllOffMinutes(30)
        model.toggleAllOff()
        check(abs((model.timerFireDate?.timeIntervalSinceNow ?? 0) - 1800) < 2, "the minutes from Settings are used")
        model.setAllOffMinutes(7)
        check(model.allOffMinutes == 30, "unknown delays are ignored")
        model.cancelTimer()
        // Room timers: one per room, next to the All off timer, same minutes.
        let rooms = AppModel(demo: true)
        let living = rooms.sections.first { $0.id == "living" }!, office = rooms.sections.first { $0.id == "office" }!
        rooms.toggleRoomTimer(living); rooms.toggleRoomTimer(office); rooms.toggleAllOff()
        check(rooms.roomTimers.count == 2 && rooms.timerFireDate != nil, "room timers run side by side with All off")
        check(abs((rooms.roomTimers["living"]?.fireDate?.timeIntervalSinceNow ?? 0) - 300) < 2, "a room uses the minutes from Settings")
        rooms.toggleRoomTimer(living)
        check(rooms.roomTimers.keys.sorted() == ["office"] && rooms.timerFireDate != nil, "stopping one room leaves the other timers")
        rooms.setRoomHidden("office", true)
        check(rooms.roomTimers.isEmpty, "hiding a room stops its timer")
        rooms.setRoomHidden("office", false); rooms.toggleRoomTimer(office); rooms.allOffNow()
        check(rooms.roomTimers.isEmpty, "All off right away clears room timers")

        let instant = AppModel(demo: true)
        instant.setAllOffMinutes(0)
        check(instant.roomTimerMinutes == 5, "a room waits 5 minutes when All off is right away")
        instant.toggleAllOff()
        check(instant.timerFireDate == nil && instant.onCount == 0, "Right away switches off without a timer")

        // All off leaves hidden lamps as they are.
        model.hide(model.lamps["1"]!)
        model.setRoomHidden("office", true)
        model.allOffNow()
        check(model.onCount == 0, "all off switches every shown lamp off")
        check(model.lamps["1"]?.isOn == true && model.lamps["5"]?.isOn == true, "hidden lamps and rooms stay on")
        model.unhideAll()

        model.allOffNow()
        check(!model.anyOn && model.onCount == 0, "all off")
    }

    // MARK: Right-click menu

    private static func menuTests() {
        var fired: [String] = []
        func menu(_ cap: LampCapability) -> NSMenu {
            LampMenu.make(lamp: demoLamp(capability: cap), onColor: { fired.append($0.name) },
                          onWhite: { fired.append($0.name) },
                          onRename: { fired.append("rename") }, onHide: { fired.append("hide") })
        }
        let color = menu(.color(whites: 153...500))
        check(color.items.count == 4 && color.items[0].view != nil && color.items[1].isSeparatorItem,
              "color lamp menu: colors, separator, rename, hide")
        check(menu(.whites(153...454)).items.count == 4, "ambiance lamp menu has the whites section")
        let single = menu(.single)
        check(single.items.count == 4 && single.items[0].title == LampMenu.singleColorNote
              && !single.items[0].isEnabled && single.items[1].isSeparatorItem
              && single.items.suffix(2).map(\.title) == ["Rename in Glow…", "Hide from Glow"],
              "single lamp: a disabled one-color note, separator, rename, hide")

        for item in single.items where item.action != nil { _ = (item.target as AnyObject?)?.perform(item.action) }
        check(fired == ["rename", "hide"], "menu items run their actions: \(fired)")

        let height = color.items[0].view?.frame.height ?? 0
        check(height > 60 && height < 160, "color section has a sensible height: \(height)")
        printedMenuTests()
        rightClickTests()
        lampIconTests()
        marqueeTests()
        scrollBarTests()
    }

    private static func lampIconTests() {
        let types: [String?: LampIcon] = [
            "ceiling_round": .ceilingLight, "ceiling_square": .ceilingLight, "recessed_ceiling": .ceilingLight,
            "pendant_round": .ceilingLight, "pendant_long": .ceilingLight, "hue_centris": .ceilingLight,
            "floor_shade": .floorLamp, "floor_lantern": .floorLamp, "hue_signe": .floorLamp,
            "table_shade": .deskLamp, "table_wash": .deskLamp, "hue_go": .deskLamp, "hue_iris": .deskLamp,
            "hue_bloom": .deskLamp, "flexible_lamp": .deskLamp,
            "hue_lightstrip": .lightStrip, "hue_lightstrip_tv": .lightStrip, "hue_play": .lightStrip, "hue_tube": .lightStrip,
            "sultan_bulb": .bulb, "classic_bulb": .bulb, "candle_bulb": .bulb, "unknown_archetype": .bulb,
            "plug": .bulb, "": .bulb, nil: .bulb, "CEILING_ROUND": .ceilingLight,
        ]
        for (type, icon) in types {
            check(LampIcon(archetype: type) == icon, "Hue type \(type ?? "none") → \(icon.title)")
        }
        for icon in LampIcon.allCases {
            check(NSImage(systemSymbolName: icon.symbol, accessibilityDescription: nil) != nil, "\(icon.title) has a symbol on this macOS")
        }

        let suite = "com.merterbil.glow.scratch.icons"
        UserDefaults().removePersistentDomain(forName: suite)
        let prefs = Preferences(defaults: UserDefaults(suiteName: suite)!)
        let model = AppModel(demo: true, preferences: prefs)
        let desk = model.lamps["5"]!, strip = model.lamps["4"]!, shelf = model.lamps["6"]!
        check(model.icon(for: desk) == .deskLamp && model.icon(for: strip) == .lightStrip && model.icon(for: shelf) == .bulb,
              "icons start from the Hue type")
        model.setIcon(.floorLamp, for: desk)
        check(model.icon(for: desk) == .floorLamp, "a pick in Glow wins over the Hue type")
        var retyped = desk
        retyped.archetype = "hue_lightstrip"
        check(model.icon(for: retyped) == .floorLamp, "the pick stays when the Hue type changes")
        check(AppModel(demo: true, preferences: prefs).icon(for: desk) == .floorLamp, "the pick is remembered across a relaunch")
        prefs.lampIcons = ["6": "spaceship"]
        check(AppModel(demo: true, preferences: prefs).icon(for: shelf) == .bulb, "an unknown saved icon falls back to the Hue type")
        prefs.forgetBridge()
        check(prefs.lampIcons["6"] != nil, "forgetting the bridge keeps the icons, like the names")
        UserDefaults().removePersistentDomain(forName: suite)

        // The picker's menu, both kinds.
        var picked: LampIcon?
        let entries = LampIconPicker.entries(current: .ceilingLight) { picked = $0 }
        check(entries.count == 5, "the icon menu lists five icons")
        let checked = entries.compactMap { if case .choice(let title, _, true, _) = $0 { title } else { nil } }
        check(checked == ["Ceiling light"], "only the current icon is checked: \(checked)")
        let native = NSMenu(entries)
        check(native.items.count == 5 && native.items.allSatisfy { $0.image != nil }
              && native.items.filter { $0.state == .on }.map(\.title) == ["Ceiling light"],
              "native icon menu: pictures and one check mark")
        native.performActionForItem(at: 3)
        check(picked == .floorLamp, "choosing in the native menu picks that icon")
        let state = PrintedMenuState(entries: entries)
        state.move(1); state.move(1)
        state.runHighlighted()
        check(picked == .deskLamp, "printed icon menu: arrow keys and Return pick an icon")
    }

    private static func marqueeTests() {
        check(!Marquee.overflows(text: 80, visible: 80) && !Marquee.overflows(text: 80, visible: 0) && Marquee.overflows(text: 90, visible: 80),
              "only a name that doesn't fit slides")
        let lap = Marquee.rest + Double((100 + Marquee.gap) / Marquee.speed)
        check(Marquee.offset(at: 0, text: 100) == 0 && Marquee.offset(at: Marquee.rest, text: 100) == 0, "the name rests first")
        check(abs(Marquee.offset(at: Marquee.rest + 1, text: 100) - Marquee.speed) < 0.01, "then slides at a steady speed")
        check(abs(Marquee.offset(at: lap - 0.001, text: 100) - (100 + Marquee.gap)) < 0.1 && Marquee.offset(at: lap + 0.5, text: 100) == 0,
              "a lap ends where the second copy sits at the start, so the loop has no jump")
        check(Marquee.offset(at: -5, text: 100) == 0, "a clock set back doesn't move it")
    }

    private static func scrollBarTests() {
        let top = RisoScrollBar(visible: 500, total: 1000, offset: 0, track: 400)
        check(top.isNeeded && top.thumb == 200 && top.thumbTop == 0, "half the content fits: half a thumb, at the top")
        let end = RisoScrollBar(visible: 500, total: 1000, offset: 500, track: 400)
        check(end.thumbTop == 200, "scrolled to the end: the thumb is at the bottom")
        check(top.offset(forThumbTop: 100) == 250 && top.offset(forThumbTop: 999) == 500 && top.offset(forThumbTop: -9) == 0,
              "dragging maps back to offsets and stops at both ends")
        check(!RisoScrollBar(visible: 500, total: 480, offset: 0, track: 400).isNeeded, "no scrollbar when everything fits")

        let handle = ScrollHandle()
        let host = NSHostingView(rootView: RisoScroll(handle: handle) { Color.red.frame(width: 100, height: 900) }.frame(width: 120, height: 300))
        host.frame = NSRect(x: 0, y: 0, width: 120, height: 300)
        let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.2))
        check(handle.scrollView?.documentVisibleRect.minY == 0, "the content starts at the top")
        handle.scroll(to: 250)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        check(handle.scrollView?.documentVisibleRect.minY == 250, "dragging the scrollbar moves the real scroll view: \(String(describing: handle.scrollView?.documentVisibleRect))")
    }

    /// Where a right-click lands in the real layout: tiles open their own menu, everything else in a room the room's.
    private static func rightClickTests() {
        for design in DesignSetting.allCases {
            let model = AppModel(demo: true)
            model.setDesign(design)
            let host = NSHostingView(rootView: PopoverView().environment(model))
            host.frame = NSRect(origin: .zero, size: host.fittingSize)
            let window = NSWindow(contentRect: host.frame, styleMask: .borderless, backing: .buffered, defer: false)
            window.isReleasedWhenClosed = false
            window.contentView = host
            for _ in 0..<2 {
                host.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.3))
                window.setContentSize(host.fittingSize)
            }
            var catchers: [String: [NSView]] = [:]
            func collect(_ view: NSView) {
                if let catcher = view as? RightClickCatcher.CatcherView { catchers[catcher.name, default: []].append(catcher) }
                view.subviews.forEach(collect)
            }
            collect(host)
            RightClickCatcher.CatcherView.pretendRightClick = true
            defer { RightClickCatcher.CatcherView.pretendRightClick = false }
            func hit(_ point: NSPoint) -> String {
                let target = host.hitTest(host.superview?.convert(point, from: nil) ?? point)
                return (target as? RightClickCatcher.CatcherView)?.name ?? "nothing (\(target.map { String(describing: type(of: $0)) } ?? "nil"))"
            }
            func frame(_ name: String) -> NSRect? {
                catchers[name]?.map { $0.convert($0.bounds, to: nil) }.max { $0.height < $1.height }
            }
            // Living Room has four lamps: TV Strip (4) sits alone in the second row.
            guard let strip = frame("lamp 4"), let room = frame("room living") else {
                check(false, "\(design): found the room and its lamp: \(catchers.keys.sorted())")
                continue
            }
            check(hit(NSPoint(x: strip.midX, y: strip.midY)) == "lamp 4", "\(design): a tile keeps its own menu")
            for x in [strip.maxX + 4, strip.maxX + 60, room.maxX - 60, room.maxX - 3] {
                let found = hit(NSPoint(x: x, y: strip.midY))
                check(found == "room living", "\(design): empty space at x \(Int(x)) opens the room menu, not \(found)")
            }
            for x in [room.minX + 40, room.midX, room.maxX - 30] {
                let found = hit(NSPoint(x: x, y: room.maxY - 14))
                check(found == "room living", "\(design): the title row at x \(Int(x)) opens the room menu, not \(found)")
            }
        }
        let model = AppModel(demo: true)
        let living = model.sections.first { $0.id == "living" }!
        let titles = { NSMenu(RoomMenu.entries(living, model: model)).items.filter { !$0.isSeparatorItem }.map(\.title) }
        check(titles() == ["Turn off Living Room in 5 min", "Hide Living Room from Glow", "Lamps & Rooms…"], "room menu: \(titles())")
        model.toggleRoomTimer(living)
        check(titles().first == "Stop the timer for Living Room", "room menu while counting: \(titles())")
    }

    /// The Risograph menu's own panel: keys, clicks outside, never key, gone with its window.
    private static func printedMenuTests() {
        func key(_ code: UInt16) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                             characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: code)!
        }
        func click(_ type: NSEvent.EventType, in window: NSWindow) -> NSEvent {
            NSEvent.mouseEvent(with: type, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                               context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        }
        let parent = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 200, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
        parent.isReleasedWhenClosed = false
        parent.alphaValue = 0
        parent.orderFront(nil)
        defer { parent.orderOut(nil) }
        var fired: [String] = []
        let entries = LampMenu.printed(lamp: demoLamp(capability: .color(whites: 153...500)), onColor: { _ in }, onWhite: { _ in },
                                       onRename: { fired.append("rename") }, onHide: { fired.append("hide") })
        func open() -> PrintedMenu { PrintedMenu.show(entries, at: NSPoint(x: 150, y: 300), from: parent) }

        var menu = open()
        check(!menu.panel.canBecomeKey && parent.childWindows?.contains(menu.panel) == true, "printed menu never takes the key window")
        check(menu.panel.frame.width > 200 && menu.panel.frame.height > 120, "printed menu has a size: \(menu.panel.frame.size)")
        check(menu.handle(key(125)) && menu.state.highlighted == 2, "↓ highlights the first item, not the colors")
        _ = menu.handle(key(125)); _ = menu.handle(key(125))
        check(menu.state.highlighted == 2, "↓ wraps around")
        _ = menu.handle(key(126)); _ = menu.handle(key(36))
        check(fired == ["hide"] && PrintedMenu.current == nil, "Return runs the item and closes: \(fired)")

        menu = open()
        check(menu.handle(key(53)) && PrintedMenu.current == nil && parent.childWindows?.isEmpty != false, "Esc closes")
        menu = open()
        check(!menu.handle(click(.leftMouseDown, in: menu.panel)) && PrintedMenu.current === menu, "a click inside reaches the menu")
        check(menu.handle(click(.leftMouseDown, in: parent)) && PrintedMenu.current == nil, "a click outside only closes it")
        menu = open()
        check(!menu.handle(click(.rightMouseDown, in: parent)) && PrintedMenu.current == nil, "a right-click outside goes on to the next tile")
        let first = open(), second = open()
        check(!first.panel.isVisible && PrintedMenu.current === second, "only one menu at a time")
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: parent)
        check(PrintedMenu.current == nil, "closes with the popover")
        check(fired == ["hide"], "closing runs nothing")
    }

    // MARK: Arrange & hide, room switch, appearance (0.2.0)

    private static func arrangeTests() {
        let model = AppModel(demo: true)
        let titles = { model.sections.map(\.title) }
        check(titles() == ["Bedroom", "Living Room", "Office", "Other"], "default room order: \(titles())")

        model.moveRoom("office", to: "bedroom")
        check(titles() == ["Office", "Bedroom", "Living Room", "Other"], "room moved to the top: \(titles())")
        model.moveRoom("other", to: "bedroom")
        check(titles() == ["Office", "Other", "Bedroom", "Living Room"], "Other can move too: \(titles())")

        let living = { model.sections.first { $0.id == "living" }!.lamps.map(\.hueName) }
        check(living() == ["Ceiling", "Corner", "Floor", "TV Strip"], "default lamp order by name")
        model.moveLamp("4", to: "2")          // TV Strip to the front
        check(living() == ["TV Strip", "Ceiling", "Corner", "Floor"], "lamp moved to the front: \(living())")
        model.moveLamp("4", to: "8")          // across rooms: ignored
        check(living().first == "TV Strip", "a lamp can't be moved into another room")
        check(model.sections.first { $0.id == "office" }!.lamps.count == 3, "other rooms unchanged")

        model.setRoomHidden("bedroom", true)
        check(!titles().contains("Bedroom"), "hidden room leaves the lights page")
        check(model.sections(includeHidden: true).contains { $0.id == "bedroom" && $0.isHidden }, "…but shows in Arrange & Hide")
        check(model.visibleLampCount == 10, "counts skip the hidden room: \(model.visibleLampCount)")
        let lamp = model.lamps["3"]!
        model.setLampHidden(lamp, true)
        check(!living().contains("Corner") && model.hiddenCount == 2, "hidden lamp + room counted")
        model.setLampHidden(lamp, false)
        check(living().contains("Corner"), "lamp shown again")
        model.unhideAll()
        check(titles().contains("Bedroom") && model.hiddenCount == 0, "Show All brings everything back")

        model.resetArrangement()
        check(titles() == ["Bedroom", "Living Room", "Office", "Other"], "reset order")

        // Settings window: list-style drag of lamps, ↑/↓ for rooms.
        model.moveLamps(in: "living", from: IndexSet(integer: 3), to: 0)   // TV Strip to the top
        check(living() == ["TV Strip", "Ceiling", "Corner", "Floor"], "drag lamp to the top: \(living())")
        model.moveLamps(in: "living", from: IndexSet(integer: 0), to: 4)   // and to the bottom
        check(living() == ["Ceiling", "Corner", "Floor", "TV Strip"], "drag lamp to the bottom: \(living())")
        model.moveRoom("office", by: -1)
        check(titles() == ["Bedroom", "Office", "Living Room", "Other"], "room ↑: \(titles())")
        model.moveRoom("bedroom", by: -1)
        check(titles().first == "Bedroom", "first room can't go further up")
        model.moveRoom("other", by: 1)
        check(titles().last == "Other", "last room can't go further down")
        model.resetArrangement()

        // Room switch: the whole room, reachable lamps only.
        let office = model.sections.first { $0.id == "office" }!
        model.setRoom(office, on: true)
        check(model.sections.first { $0.id == "office" }!.lamps.allSatisfy(\.isOn), "room switch turns the room on")
        check(model.sections.first { $0.id == "living" }!.lamps.contains { !$0.isOn }, "other rooms untouched")
        model.setRoom(model.sections.first { $0.id == "office" }!, on: false)
        check(!model.sections.first { $0.id == "office" }!.anyOn, "room switch turns the room off")
        let other = model.sections.first { $0.id == "other" }!
        model.setRoom(other, on: true)
        check(model.lamps["13"]?.isOn == false, "unreachable lamp isn't switched")

        // Review fixes: the room switch reflects the whole room, hidden lamps included.
        let livingSection = model.sections.first { $0.id == "living" }!
        model.setRoom(livingSection, on: false)
        model.setLampHidden(model.lamps["3"]!, true)            // hide Corner…
        model.toggle(model.lamps["3"]!)                         // …and turn it on
        check(model.sections.first { $0.id == "living" }!.anyOn, "switch shows on while a hidden lamp is on")
        model.setRoom(model.sections.first { $0.id == "living" }!, on: false)
        check(model.lamps["3"]?.isOn == false, "switching the room off also turns off the hidden lamp")
        model.setLampHidden(model.lamps["3"]!, false)
        // Hidden ids of things no longer on the bridge aren't counted.
        let stalePrefs = Preferences.scratch()
        stalePrefs.hiddenLampIDs = ["gone-lamp"]
        stalePrefs.hiddenRoomIDs = ["gone-room"]
        check(AppModel(demo: true, preferences: stalePrefs).hiddenCount == 0, "deleted lamps/rooms aren't counted as hidden")
        // Upgrading from 0.1.x (paired, but no "last seen version" yet) shows the banner.
        let upgrader = Preferences.scratch()
        upgrader.bridgeHost = "10.0.0.2"
        check(AppModel(demo: false, preferences: upgrader, keyStore: .selfTest).hasUnseenUpdate, "banner for 0.1.x upgraders")

        // Appearance is remembered.
        let prefs = Preferences.scratch()
        let a = AppModel(demo: false, preferences: prefs, keyStore: .selfTest)
        a.setAppearance(.dark)
        check(AppModel(demo: false, preferences: prefs, keyStore: .selfTest).appearance == .dark, "appearance persists")
        a.setAppearance(.system)

        // So are the design and the All off minutes; a broken value falls back to the default.
        check(a.design == .standard, "Boring stays the default design")
        a.setDesign(.risograph); a.setAllOffMinutes(15)
        let again = AppModel(demo: false, preferences: prefs, keyStore: .selfTest)
        check(again.design == .risograph && again.allOffMinutes == 15, "design and All off minutes persist")
        prefs.design = "nope"; prefs.allOffMinutes = -3
        let broken = AppModel(demo: false, preferences: prefs, keyStore: .selfTest)
        check(broken.design == .standard && broken.allOffMinutes == 5, "bad saved values fall back")

        // Update banner: new install → none; version change → shown once.
        let fresh = Preferences.scratch()
        check(!AppModel(demo: false, preferences: fresh, keyStore: .selfTest).hasUnseenUpdate, "no banner on first install")
        fresh.lastSeenVersion = "0.0.1"
        let updated = AppModel(demo: false, preferences: fresh, keyStore: .selfTest)
        check(updated.hasUnseenUpdate, "banner after an update")
        updated.markUpdateSeen()
        check(!AppModel(demo: false, preferences: fresh, keyStore: .selfTest).hasUnseenUpdate, "banner gone once seen")
    }

    private static func releaseNotesTests() {
        let notes = ReleaseNotes.load()
        check(notes.count >= 3, "release notes found: \(notes.count) versions")
        check(notes.first?.version.first?.isNumber == true, "newest version first: \(notes.first?.version ?? "-")")
        check(notes.allSatisfy { !$0.lines.isEmpty }, "every version has notes")
        let parsed = ReleaseNotes.parse("# T\n\n## 9.9 (build 1): x\n### Fixed\n- **a** b\nplain\n")
        check(parsed.count == 1 && parsed[0].version == "9.9" && parsed[0].lines.count == 3, "parser handles headings, bullets, text")
    }

    // MARK: Auto-update (0.3.3)

    private static func updaterTests() {
        func answer(tag: String, dmg: String = "https://github.com/merbil/glow/releases/download/v0.3.4/Glow-0.3.4.dmg",
                    prerelease: Bool = false) -> Data {
            Data("""
            {"tag_name":"\(tag)","draft":false,"prerelease":\(prerelease),"html_url":"https://github.com/merbil/glow/releases/tag/\(tag)",
             "assets":[{"name":"notes.txt","browser_download_url":"https://github.com/merbil/glow/releases/download/\(tag)/notes.txt"},
                       {"name":"Glow.dmg","browser_download_url":"\(dmg)"}]}
            """.utf8)
        }
        let release = Updater.parse(answer(tag: "v0.3.4"))
        check(release?.version == "0.3.4" && release?.downloadURL.lastPathComponent == "Glow-0.3.4.dmg",
              "update: reads the version and the DMG from GitHub's answer")
        check(Updater.parse(answer(tag: "v0.3.4", prerelease: true)) == nil, "update: ignores pre-releases")
        check(Updater.parse(answer(tag: "v0.3.4", dmg: "https://evil.example/Glow.dmg")) == nil,
              "update: refuses a download outside Glow's GitHub releases")
        check(Updater.parse(answer(tag: "v0.3.4", dmg: "http://github.com/merbil/glow/releases/download/v0.3.4/Glow.dmg")) == nil,
              "update: refuses a download over plain HTTP")
        check(Updater.parse(answer(tag: "v1.0<script>")) == nil, "update: refuses a strange version tag")
        check(Updater.parse(Data("not json".utf8)) == nil, "update: survives a broken answer")
        check(Updater.isNewer("0.3.10", than: "0.3.9") && Updater.isNewer("1.0", than: "0.9.9")
              && !Updater.isNewer("0.3.3", than: "0.3.3") && !Updater.isNewer("0.3", than: "0.3.0"),
              "update: compares versions number by number")
        Updater.shared.start()      // this binary is not in a .app, so the guard must keep it off
        check(!Updater.shared.isRunning, "update: no checks outside the app bundle (tests, demo)")

        // The download must be exactly this version's DMG in Glow's own releases.
        let base = "https://github.com/merbil/glow/releases/download"
        func allowed(_ url: String, _ version: String = "0.3.4") -> Bool {
            URL(string: url).map { Updater.isAllowedDownload($0, version: version) } ?? false
        }
        check(allowed("\(base)/v0.3.4/Glow-0.3.4.dmg"), "update: the real URL shape passes")
        let bad = [
            "\(base)/../../../../attacker/repo/releases/download/v0.3.4/Glow.dmg": "dot segments",
            "\(base)/%2e%2e/%2e%2e/attacker/repo/releases/download/v0.3.4/Glow.dmg": "%2e%2e",
            "\(base)/..%2f..%2fattacker/repo/releases/download/v0.3.4/Glow.dmg": "..%2f",
            "\(base)/v0.3.4/%2E%2E%2FGlow.dmg": "%2E and %2F",
            "\(base)/v0.3.4\\Glow.dmg": "backslash",
            "https://github.com:8443/merbil/glow/releases/download/v0.3.4/Glow.dmg": "port",
            "https://evil@github.com/merbil/glow/releases/download/v0.3.4/Glow.dmg": "user",
            "https://evil:pw@github.com/merbil/glow/releases/download/v0.3.4/Glow.dmg": "user and password",
            "\(base)/v0.3.4/Glow.dmg?x=1": "query",
            "\(base)/v0.3.4/Glow.dmg#frag": "fragment",
            "\(base)/v0.3.5/Glow.dmg": "tag that is not this version",
            "\(base)/0.3.4/Glow.dmg": "tag without the v",
            "\(base)/v0.3.4/Glow.zip": "not a DMG",
            "\(base)/v0.3.4/sub/Glow.dmg": "extra path segment",
            "\(base)/v0.3.4": "missing file",
            "https://github.com/other/glow/releases/download/v0.3.4/Glow.dmg": "other owner",
            "https://GITHUB.COM/merbil/glow/releases/download/v0.3.4/Glow.dmg": "other host spelling",
            "http://github.com/merbil/glow/releases/download/v0.3.4/Glow.dmg": "plain HTTP",
        ]
        for (url, why) in bad { check(!allowed(url), "update: refuses \(why)") }

        // Versions: ASCII digits, one to four numbers, no empty parts, at most 32 characters.
        for good in ["0", "1.2", "0.3.4", "1.2.3.4"] { check(Updater.isValidVersion(good), "version \(good) is valid") }
        for evil in ["", "1..2", ".1", "1.", "1.2.3.4.5", "٣.1", "½", "Ⅻ", "1.0-rc1", "1.0<script>", "v1.0", " 1.0",
                     String(repeating: "1", count: 33)] {
            check(!Updater.isValidVersion(evil), "version \(evil.prefix(12).debugDescription) is refused")
        }
        check(Updater.isNewer("0.3.0", than: "0.3") == false && Updater.isNewer("0.3.1", than: "0.3")
              && !Updater.isNewer("0.3", than: "0.3.1"), "update: versions of unequal length compare")

        // An answer that can't be used is a failed check (retried within the hour), not "up to date".
        let suite = "com.merterbil.glow.scratch.updater"
        UserDefaults().removePersistentDomain(forName: suite)
        let scratch = UserDefaults(suiteName: suite)!
        let updater = Updater(defaults: scratch)
        check(updater.automaticChecks && updater.state == .idle, "update: new setup checks automatically, nothing known yet")
        updater.finish(with: Data(#"{"tag_name":"v9.9.9","assets":[{"name":"notes.txt","browser_download_url":"\#(base)/v9.9.9/notes.txt"}]}"#.utf8))
        check(updater.state == .failed && scratch.object(forKey: "lastUpdateCheck") == nil, "update: a release without a DMG is a failure")
        updater.finish(with: Data("not json".utf8))
        check(updater.state == .failed && scratch.object(forKey: "lastUpdateCheck") == nil, "update: an unparseable answer is a failure")

        // A found release survives a restart and a failed check; it is checked again when loaded.
        updater.finish(with: answer(tag: "v9.9.9", dmg: "\(base)/v9.9.9/Glow-9.9.9.dmg"))
        check(updater.available?.version == "9.9.9" && scratch.object(forKey: "lastUpdateCheck") != nil, "update: newer release is kept")
        updater.finish(with: Data("not json".utf8))
        check(updater.state == .failed && updater.available?.version == "9.9.9", "update: a failed check doesn't hide it")
        check(Updater(defaults: scratch).available?.version == "9.9.9", "update: remembered across a relaunch")
        scratch.set("\(base)/../../../x/y/releases/download/v9.9.9/Glow.dmg", forKey: "latestReleaseURL")
        check(Updater(defaults: scratch).available == nil, "update: a tampered remembered URL is refused")
        scratch.set("\(base)/v9.9.9/Glow-9.9.9.dmg", forKey: "latestReleaseURL")
        scratch.set("0.0.1", forKey: "latestReleaseVersion")
        check(Updater(defaults: scratch).available == nil, "update: a remembered release that isn't newer is dropped")
        UserDefaults().removePersistentDomain(forName: suite)

        // The setting, and when a check is due. A last check in the future counts as due.
        let now = Date()
        check(Updater.isDue(last: nil, now: now) && !Updater.isDue(last: now.addingTimeInterval(-3600), now: now)
              && Updater.isDue(last: now.addingTimeInterval(-90_000), now: now), "update: due after a day")
        check(Updater.isDue(last: now.addingTimeInterval(86_400 * 400), now: now), "update: a last check in the future is due")
        let off = Updater(defaults: scratch)
        off.automaticChecks = false
        check(scratch.object(forKey: "autoUpdateCheck") as? Bool == false && !Updater(defaults: scratch).automaticChecks,
              "update: the automatic setting is remembered")
        UserDefaults().removePersistentDomain(forName: suite)
        check(Updater.latestReleaseURL.path == "/repositories/\(Updater.repositoryID)/releases/latest",
              "update: asks for the release by repository ID")

        // One-click update: redirect hosts, size cap, where Glow can't replace itself, leftovers, states.
        func hostOK(_ url: String) -> Bool { URL(string: url).map(UpdateInstaller.isAllowedHost) ?? false }
        check(hostOK("https://github.com/merbil/glow/releases/download/v1/Glow.dmg")
              && hostOK("https://objects.githubusercontent.com/x") && hostOK("https://release-assets.githubusercontent.com/x"),
              "install: GitHub's download hosts are allowed")
        for evil in ["http://github.com/x", "https://evil.example/x", "https://github.com.evil.example/x", "https://githubusercontent.com/x",
                     "https://user@github.com/x", "https://github.com:8443/x", "https://raw.githubusercontent.com/x", "file:///tmp/x"] {
            check(!hostOK(evil), "install: refuses redirect to \(evil)")
        }
        let cap = UpdateInstaller.maxDownloadBytes
        check(cap == 60 * 1024 * 1024 && !UpdateInstaller.exceedsCap(expected: cap, received: cap)
              && UpdateInstaller.exceedsCap(expected: cap + 1, received: 0) && UpdateInstaller.exceedsCap(expected: -1, received: cap + 1)
              && !UpdateInstaller.exceedsCap(expected: -1, received: 0), "install: size cap on announced and streamed size")
        check(!UpdateInstaller.pathBlocksInstall("/Applications/Glow.app") && !UpdateInstaller.pathBlocksInstall("/Users/me/Applications/Glow.app"),
              "install: a normal app location is fine")
        check(UpdateInstaller.pathBlocksInstall("/private/var/folders/x/AppTranslocation/ABC/d/Glow.app")
              && UpdateInstaller.pathBlocksInstall("/Volumes/Glow/Glow.app") && UpdateInstaller.pathBlocksInstall("/tmp/.build/debug/Glow"),
              "install: translocated, DMG and non-app locations fall back")
        check(!UpdateInstaller.canInstall(at: Bundle.main.bundleURL), "install: this test binary is not an installable app")
        check(UpdateInstaller.isLeftover(name: ".Glow-update-ABC", isDirectory: true, isSymlink: false)
              && !UpdateInstaller.isLeftover(name: ".Glow-update-ABC", isDirectory: false, isSymlink: false)
              && !UpdateInstaller.isLeftover(name: ".Glow-update-ABC", isDirectory: true, isSymlink: true)
              && !UpdateInstaller.isLeftover(name: ".Glow-update-", isDirectory: true, isSymlink: false)
              && !UpdateInstaller.isLeftover(name: "Glow-update-ABC", isDirectory: true, isSymlink: false)
              && !UpdateInstaller.isLeftover(name: "Glow.app", isDirectory: true, isSymlink: false), "install: leftover cleanup is prefix-only")
        let sandbox = FileManager.default.temporaryDirectory.appendingPathComponent("glow-leftover-\(UUID().uuidString)")
        let fileManager = FileManager.default
        try? fileManager.createDirectory(at: sandbox.appendingPathComponent(".Glow-update-A/inner/.Glow-update-B"), withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: sandbox.appendingPathComponent("Other/.Glow-update-C"), withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: sandbox.appendingPathComponent("keep"), withIntermediateDirectories: true)
        fileManager.createFile(atPath: sandbox.appendingPathComponent(".Glow-update-file").path, contents: Data())
        try? fileManager.createSymbolicLink(at: sandbox.appendingPathComponent(".Glow-update-link"), withDestinationURL: sandbox.appendingPathComponent("keep"))
        UpdateInstaller.removeLeftovers(in: sandbox)
        check(!fileManager.fileExists(atPath: sandbox.appendingPathComponent(".Glow-update-A").path)
              && fileManager.fileExists(atPath: sandbox.appendingPathComponent("Other/.Glow-update-C").path)
              && fileManager.fileExists(atPath: sandbox.appendingPathComponent(".Glow-update-file").path)
              && fileManager.fileExists(atPath: sandbox.appendingPathComponent("keep").path)
              && (try? fileManager.destinationOfSymbolicLink(atPath: sandbox.appendingPathComponent(".Glow-update-link").path)) != nil,
              "install: cleanup removes only top-level staging folders")
        try? fileManager.removeItem(at: sandbox)

        // This debug binary against its own requirement: itself passes, other code and a wrong identity don't.
        let binary = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath()
        if let requirement = try? UpdateInstaller.runningRequirement() {
            check((try? UpdateInstaller.checkSignature(of: binary, requirement: requirement)) != nil, "install: the running build meets its own requirement")
            check((try? UpdateInstaller.checkSignature(of: URL(fileURLWithPath: "/bin/ls"), requirement: requirement)) == nil,
                  "install: other code doesn't meet it")
            check((try? UpdateInstaller.verify(app: binary, requirement: requirement, bundleID: "x", version: "9.9.9", currentVersion: "0.1")) == nil,
                  "install: a non-bundle is refused")
        } else {
            check(false, "install: the running build has a designated requirement")
        }

        let notRunning: [Updater.State] = [.idle, .checking, .upToDate, .failed]
        check(Updater.State.downloading.progressText == "Downloading…" && Updater.State.verifying.progressText == "Checking the update…"
              && Updater.State.installing.progressText == "Installing…"
              && notRunning.allSatisfy { $0.progressText == nil && $0.notice == nil }
              && Updater.State.available(Updater.Release(version: "1", downloadURL: Updater.latestReleaseURL)).progressText == nil,
              "install: states map to progress texts")
        check(Updater.State.installFailed.notice == "Couldn't update automatically, but you can download it instead."
              && Updater.State.needsManualDownload.notice?.hasPrefix("Glow can't replace itself where it is now.") == true
              && Updater.State.installFailed.progressText == nil, "install: failure and fallback texts")
    }

    // MARK: Bridge trust

    /// Stands in for the URL loading system, which is what normally supplies a challenge's sender.
    private final class NoSender: NSObject, URLAuthenticationChallengeSender {
        func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
        func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
        func cancel(_ challenge: URLAuthenticationChallenge) {}
    }

    private static func trustTests() {
        func disposition(host: String, expecting: String?) -> URLSession.AuthChallengeDisposition? {
            let trust = BridgeTrust(host: expecting, pinnedFingerprint: nil)
            let space = URLProtectionSpace(host: host, port: 443, protocol: "https", realm: nil,
                                           authenticationMethod: NSURLAuthenticationMethodServerTrust)
            let challenge = URLAuthenticationChallenge(protectionSpace: space, proposedCredential: nil, previousFailureCount: 0,
                                                       failureResponse: nil, error: nil, sender: NoSender())
            var result: URLSession.AuthChallengeDisposition?
            trust.urlSession(URLSession.shared, didReceive: challenge) { disposition, _ in result = disposition }
            return result
        }
        check(disposition(host: "evil.example", expecting: "192.168.1.20") == .cancelAuthenticationChallenge,
              "trust: a challenge for another host is cancelled, never handed to the system")
        check(disposition(host: "192.168.1.20", expecting: nil) == .cancelAuthenticationChallenge,
              "trust: a client with no host cancels")
        check(disposition(host: "192.168.1.20", expecting: "192.168.1.20") == .cancelAuthenticationChallenge,
              "trust: the right host without a certificate is cancelled too")
    }

    // MARK: Key storage (no Keychain prompts)

    private static func keyStoreTests() {
        let store = KeyStore.selfTest
        store.delete("probe")
        check(!store.exists("probe") && store.get("probe") == nil, "empty store has no key")
        store.set("SECRET-123", for: "probe")
        check(store.get("probe") == "SECRET-123", "key round-trips through the file")
        let attrs = try? FileManager.default.attributesOfItem(atPath: store.directory.appendingPathComponent("probe").path)
        let perms = (attrs?[.posixPermissions] as? NSNumber)?.intValue ?? 0
        check(perms == 0o600, "key file is private (600), got \(String(perms, radix: 8))")
        let dirAttrs = try? FileManager.default.attributesOfItem(atPath: store.directory.path)
        let dirPerms = (dirAttrs?[.posixPermissions] as? NSNumber)?.intValue ?? 0
        check(dirPerms == 0o700, "key folder is private (700), got \(String(dirPerms, radix: 8))")
        store.set("SECRET-456", for: "probe")
        check(store.get("probe") == "SECRET-456", "overwriting keeps it private and updated")
        store.delete("probe")
        check(store.get("probe") == nil, "delete removes it")
    }

    // MARK: Countdown text

    private static func formatTests() {
        check(AllOffControl.format(300) == "5:00", "5:00")
        check([0, 5, 60].map(AllOffDelay.buttonTitle) == ["All off", "All off in 5 min", "All off in 1 hour"], "All off button titles")
        check(AllOffControl.format(299.2) == "5:00", "rounds up so it never shows 4:59 at start")
        check(AllOffControl.format(59) == "0:59", "0:59")
        check(AllOffControl.format(3600) == "1:00:00", "1:00:00")
        check(AllOffControl.format(-4) == "0:00", "never negative")
    }

    static func demoLamp(capability: LampCapability) -> Lamp {
        Lamp(id: "t", deviceID: "d", hueName: "Test", isOn: true, brightness: 50,
             xy: nil, mirek: nil, isReachable: true, capability: capability)
    }
}
#endif

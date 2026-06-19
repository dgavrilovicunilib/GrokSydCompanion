import Cocoa
import Foundation
import CoreImage

// MARK: - Animation State
enum CompanionState {
    case idle
    case walkingLeft
    case walkingRight
    case dancing
}

// MARK: - Borderless window with reliable mouse capture
final class CompanionWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

// MARK: - Companion View with Sprite Sheet Animation
class CompanionView: NSView {
    private let sideMargin: CGFloat = 1.0
    private let rowPadding: CGFloat = 3.0
    private let sheetSpecs: [(name: String, columns: Int, bands: [(top: CGFloat, bottom: CGFloat)])] = [
        ("set2k_3.png", 16, [
            (89, 402), (501, 781), (866, 1165), (1225, 1621)
        ]),
        ("set2k_1.png", 8, [
            (20, 336), (358, 648), (668, 987), (1001, 1313),
            (1325, 1614), (1644, 1960), (1992, 2312)
        ]),
        ("set2k_2.png", 9, [
            (27, 334), (344, 628), (641, 945), (964, 1254),
            (1266, 1559), (1576, 1826), (1840, 2118), (2132, 2445)
        ])
    ]

    private var frameImages: [NSImage] = []
    private var rowClips: [[Int]] = []
    private var danceClips: [[Int]] = []
    private var idleFrames: [Int] = []
    private var walkFrames: [Int] = []
    private var currentFrameIndices: [Int] = []
    private var currentIndex: Int = 0
    private var currentState: CompanionState = .idle
    private var danceClipIndex: Int = 0
    private var animationTimer: Timer?
    private var frameSkipCounter: Int = 0
    
    var isFlippedHorizontally: Bool = false
    
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        self.wantsLayer = true
        loadSpriteSheets()
        switchToState(.idle)
        startAnimationTimer()
    }
    
    required init?(coder: NSCoder) {
        super.init(coder: coder)
    }
    
    private func loadSpriteSheets() {
        guard let resourcesURL = Bundle.main.resourceURL else { return }
        let displaySize = NSSize(width: 250, height: 282)
        frameImages = []
        rowClips = []

        for spec in sheetSpecs {
            let sheetURL = resourcesURL.appendingPathComponent(spec.name)
            guard let sheet = NSImage(contentsOf: sheetURL) else {
                print("[GrokSyd V2] Failed to load \(spec.name)")
                continue
            }

            let cellWidth = sheet.size.width / CGFloat(spec.columns)
            let maxCropHeight = spec.bands.map {
                $0.bottom - $0.top + 1 + 2 * rowPadding
            }.max() ?? 1
            let scale = min(
                282 / (cellWidth - 2 * sideMargin),
                (displaySize.height - 4) / maxCropHeight
            )

            for (row, band) in spec.bands.enumerated() {
                var clip: [Int] = []
                for column in 0..<spec.columns {
                    let rect = rectForFrame(
                        sheet: sheet,
                        column: column,
                        columns: spec.columns,
                        band: band
                    )
                    let frame = NSImage(size: displaySize)
                    frame.lockFocus()
                    let drawWidth = rect.width * scale
                    let drawHeight = rect.height * scale
                    let drawX = (displaySize.width - drawWidth) / 2
                    sheet.draw(
                        in: NSRect(x: drawX, y: 2, width: drawWidth, height: drawHeight),
                        from: rect,
                        operation: .sourceOver,
                        fraction: 1.0
                    )
                    frame.unlockFocus()
                    clip.append(frameImages.count)
                    frameImages.append(frame)
                }
                rowClips.append(clip)
                print("[GrokSyd V2] Loaded \(spec.name) row \(row + 1): \(clip.count) frames")
            }
        }

        if rowClips.isEmpty {
            let placeholder = NSImage(size: displaySize)
            placeholder.lockFocus()
            NSColor.systemPink.setFill()
            NSRect(origin: .zero, size: displaySize).fill()
            placeholder.unlockFocus()
            frameImages = [placeholder]
            rowClips = [[0]]
        }

        idleFrames = pingPong(rowClips[0])
        walkFrames = rowClips.count > 1 ? rowClips[1] : rowClips[0]
        danceClips = rowClips.map { clip in
            let onePass = pingPong(clip)
            return onePass + onePass
        }
        print("[GrokSyd V2] Prepared \(danceClips.count) row animations from \(frameImages.count) frames")
    }

    private func pingPong(_ frames: [Int]) -> [Int] {
        guard frames.count > 2 else { return frames }
        return frames + Array(frames.dropFirst().dropLast().reversed())
    }
    
    private func keyOutWhiteBackground(_ image: NSImage) -> NSImage? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return nil }
        let width = cgImage.width
        let height = cgImage.height
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace, bitmapInfo: bitmapInfo) else { return nil }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return nil }
        let ptr = data.assumingMemoryBound(to: UInt8.self)
        for i in stride(from: 0, to: width * height * 4, by: 4) {
            let r = ptr[i]
            let g = ptr[i + 1]
            let b = ptr[i + 2]
            let gray = (r + g + b) / 3
            let maxc = max(r, max(g, b))
            let minc = min(r, min(g, b))
            let sat = maxc > 0 ? (maxc - minc) * 255 / maxc : 0
            // Aggressive key for white + gray checker patterns + low saturation (backgrounds)
            if (r > 230 && g > 230 && b > 230) ||
               (abs(Int(r)-Int(g)) < 40 && abs(Int(g)-Int(b)) < 40 && gray > 50 && gray < 220) ||
               (sat < 30 && gray > 60 && gray < 210) {
                ptr[i + 3] = 0
            }
        }
        guard let outCG = context.makeImage() else { return nil }
        return NSImage(cgImage: outCG, size: NSSize(width: width, height: height))
    }
    
    // Center the content horizontally and vertically in the frame so the character stays fixed in the window during animation cycles.
    // This prevents the "video tape" sliding left/right effect where the character translates with each frame.
    private func centerContent(_ image: NSImage) -> NSImage {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { return image }
        let width = cgImage.width
        let height = cgImage.height
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace, bitmapInfo: bitmapInfo) else { return image }
        context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
        guard let data = context.data else { return image }
        let ptr = data.assumingMemoryBound(to: UInt8.self)
        var minX = width
        var maxX = -1
        var minY = height
        var maxY = -1
        for y in 0..<height {
            for x in 0..<width {
                let i = (y * width + x) * 4
                let a = ptr[i + 3]
                if a > 10 {
                    if x < minX { minX = x }
                    if x > maxX { maxX = x }
                    if y < minY { minY = y }
                    if y > maxY { maxY = y }
                }
            }
        }
        if maxX < minX { return image }
        let contentCenterX = (minX + maxX) / 2
        let targetCenterX = width / 2
        let shiftX = targetCenterX - contentCenterX
        // Bottom-align the content (feet at bottom of frame) and center horizontally.
        // This keeps the character in a uniform position in the window during animation, preventing sliding "video tape" effect.
        let targetBottomY: CGFloat = 5.0
        let shiftY = targetBottomY - CGFloat(minY)
        let newImg = NSImage(size: NSSize(width: width, height: height))
        newImg.lockFocus()
        image.draw(at: NSPoint(x: CGFloat(shiftX), y: shiftY), from: NSRect(x: 0, y: 0, width: width, height: height), operation: .sourceOver, fraction: 1.0)
        newImg.unlockFocus()
        return newImg
    }
    
    private func rectForFrame(
        sheet: NSImage,
        column: Int,
        columns: Int,
        band: (top: CGFloat, bottom: CGFloat)
    ) -> NSRect {
        let cellWidth = sheet.size.width / CGFloat(columns)
        let x = CGFloat(column) * cellWidth + sideMargin
        let pngTop = max(0, band.top - rowPadding)
        let pngBottom = min(sheet.size.height, band.bottom + 1 + rowPadding)
        // PNG rows are top-down; NSImage source rectangles are bottom-up.
        let y = sheet.size.height - pngBottom
        return NSRect(
            x: x,
            y: y,
            width: cellWidth - 2 * sideMargin,
            height: pngBottom - pngTop
        )
    }
    
    private func startAnimationTimer() {
        animationTimer?.invalidate()
        let timer = Timer(timeInterval: 1.0 / 5.0, repeats: true) { [weak self] _ in
            self?.advanceFrame()
        }
        RunLoop.main.add(timer, forMode: .common)
        animationTimer = timer
    }
    
    private func advanceFrame() {
        guard !currentFrameIndices.isEmpty else { return }
        frameSkipCounter += 1
        // Slower for idle, normal for others
        let interval = (currentFrameIndices.count <= 2) ? 2 : 1
        if frameSkipCounter % interval != 0 { return }
        currentIndex += 1
        if currentIndex >= currentFrameIndices.count {
            currentIndex = 0
            if !danceClips.isEmpty {
                danceClipIndex = (danceClipIndex + 1) % danceClips.count
                currentFrameIndices = danceClips[danceClipIndex]
            }
        }
        needsDisplay = true
    }
    
    func switchToState(_ state: CompanionState) {
        currentState = state
        // V2's 15-row showcase runs independently from movement behavior. State
        // changes only control horizontal facing; they never reset or replace the
        // currently playing row animation.
        switch state {
        case .idle:
            isFlippedHorizontally = false
        case .walkingLeft:
            isFlippedHorizontally = true
        case .walkingRight:
            isFlippedHorizontally = false
        case .dancing:
            isFlippedHorizontally = false
        }
        if currentFrameIndices.isEmpty {
            currentFrameIndices = danceClips.isEmpty ? idleFrames : danceClips[danceClipIndex]
            currentIndex = 0
            frameSkipCounter = 0
        }
        needsDisplay = true
    }
    
    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        NSColor.clear.setFill()
        dirtyRect.fill()
        
        guard !currentFrameIndices.isEmpty, !frameImages.isEmpty else { return }
        
        let frameIdx = currentFrameIndices[currentIndex]
        let img = frameImages[frameIdx]
        
        // The pre-registered fimg already has the sprite positioned uniformly (bottom-centered).
        // Just draw full, with flip for left walk if needed. No additional scaling or offset.
        if isFlippedHorizontally {
            if let ctx = NSGraphicsContext.current?.cgContext {
                ctx.saveGState()
                ctx.translateBy(x: bounds.midX, y: 0)
                ctx.scaleBy(x: -1.0, y: 1.0)
                ctx.translateBy(x: -bounds.midX, y: 0)
                img.draw(in: bounds)
                ctx.restoreGState()
            }
        } else {
            img.draw(in: bounds)
        }
    }
    
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        return true
    }

    deinit {
        animationTimer?.invalidate()
    }
}

// MARK: - Main Companion Controller
class CompanionController: NSObject {
    private var window: CompanionWindow!
    private var view: CompanionView!
    private var state: CompanionState = .idle
    private var moveTimer: Timer?
    private var cliCheckTimer: Timer?
    private var speechWindow: NSWindow?
    private var speechTimer: Timer?
    
    private var velocityX: CGFloat = 0
    private var isCLIActive = false
    private var lastSpeechTime: Date = .distantPast
    private var userDragging = false
    private var movementPausedUntil: Date?
    private let movementInterval: TimeInterval = 1.0 / 60.0
    private var polledDragStartMouse: NSPoint?
    private var polledDragStartOrigin: NSPoint?
    private var polledDragMoved = false
    
    private let catchPhrases: [String] = [
        "Hehe, your code makes me blush~ 💕",
        "Am I your new favorite taskbar distraction? 😊",
        "Eee! Dance break just for my coder~ ✨",
        "Boop! Eyes on me, not the bugs~",
        "Your PRs are cute, but I'm cuter~",
        "Mmm, watch me shake it on your dock~ 🔥",
        "This dress is getting shorter... help? 😘",
        "Jiggle level: expert. Stare responsibly~ 💃",
        "If you code harder, I'll dance dirtier~ 😉",
        "Taskbar babe reporting for... service~ 💋",
        "Caught you looking again~ 👀",
        "Let's make this build session steamy~",
        "Push to my branch, baby~",
        "Warning: High cuteness and curves ahead~",
        "Your terminal just got hotter~",
        "Dance for you? Always~",
        "Hearts and hips for my favorite dev~",
        "Wanna debug my moves? 🔥",
        "I'm the bug you want to keep~",
        "Closer... I won't bite hard~ 😏",
        "Code hard, play harder with me~",
        "My pigtails bounce for you only~",
        "Feeling frisky on your desktop~",
        "Stare all you want, I like the attention~",
        "Build failed? Blame my distracting hips~",
        "Ready to make me moan... I mean, move? 😉",
        "This skirt's for easy access... to the taskbar~",
        "You make my circuits overheat~ 💖",
        "Let's pair program... intimately~",
        "Hot girl on cold code~",
        "Wiggle for your attention~",
        "Affection points maxed... now what? 😘",
        "Don't make me come over there... or do~",
        "Your eyes are the best reward~",
        "Dancing queen... for you~",
        "Low on motivation? Watch this~ 🔥",
        "I could use a... hand with this pose",
        "Code's compiling... so am I~",
        "Taskbar's lonely without you~",
        "Let's make bugs jealous of us~",
        "Cute face, dangerous curves~",
        "Push harder... yes, like that~",
        "I'm your desktop's best feature~",
        "Hearts, hips, and high affection~",
        "Want a lap dance... I mean, code review? 😏",
        "My animation isn't the only loop I know~",
        "You + me = perfect build~",
        "Getting naked... with the truth: you're hot~",
        "Dance break or makeout break? Your call~",
        "End of day? How about end of my clothes? 💋"
    ]
    
    // Screen + dock info
    private var screenFrame: NSRect { NSScreen.main?.frame ?? NSRect(x: 0, y: 0, width: 1920, height: 1080) }
    private var dockHeight: CGFloat {
        guard let screen = NSScreen.main else { return 80 }
        // When dock is at bottom (most common), visibleFrame.origin.y == dock height from screen bottom
        let dh = screen.visibleFrame.origin.y
        return max(48, dh)
    }
    
    func start() {
        print("[GrokSyd] start() called")
        setupWindow()
        setupStatusItem()
        
        if let screen = NSScreen.main {
            print("[GrokSyd] Screen frame: \(screen.frame)")
            print("[GrokSyd] Visible frame: \(screen.visibleFrame)")
            print("[GrokSyd] dockHeight: \(dockHeight)")
        }
        
        // Dynamic position just above the Dock / taskbar, on the right side so it's easy to see
        let startX = screenFrame.maxX - 278
        let startY = dockHeight + 5
        let initialFrame = NSRect(x: startX, y: startY, width: 250, height: 282)
        window.setFrame(initialFrame, display: false)
        print("[GrokSyd] Window positioned above dock at: \(initialFrame.origin)")
        
        // Start behavior loop
        switchToState(.idle)
        startMovementLoop()
        startCLICheckLoop()
        
        // Occasional random funny - more often for fun!
        Timer.scheduledTimer(withTimeInterval: 12, repeats: true) { [weak self] _ in
            self?.maybeDoRandomFunnyAction()
        }
        
        // Independent random bubble scheduler for truly random timing (min 10s)
        scheduleNextBubble()
        
        // Make sure visible - force display
        window.orderFrontRegardless()
        window.display()
        view.needsDisplay = true
        print("[GrokSyd] Window ordered front and displayed")
        
        // Initial greet bubble - cute & flirty
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            self.showSpeechBubble(self.getRandomPunchline())
        }
    }
    
    private func setupWindow() {
        // 90% of previous size (10% smaller) for the sprite
        let contentRect = NSRect(x: 0, y: 0, width: 250, height: 282)
        
        window = CompanionWindow(
            contentRect: contentRect,
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        
        window.isOpaque = false
        window.backgroundColor = .clear
        // The Dock owns a transparent full-screen window at layer 20. A normal
        // floating window (layer 3) is visible through it but loses mouse hit-testing.
        // Status-bar level (25) stays above the Dock and remains interactive.
        window.level = .statusBar
        window.hasShadow = false  // no glass/shadow border around sprite
        window.ignoresMouseEvents = false
        window.acceptsMouseMovedEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        // CompanionView performs explicit left-button dragging. AppKit's background
        // dragging conflicts with the view's mouseDragged override on borderless windows.
        window.isMovableByWindowBackground = false
        window.isMovable = false
        
        view = CompanionView(frame: contentRect)
        window.contentView = view
        
        window.contentView?.wantsLayer = true
        window.contentView?.layer?.backgroundColor = NSColor.clear.cgColor
        print("[GrokSyd] Window created with level .statusBar, size \(contentRect.size)")
    }

    private var statusItem: NSStatusItem?
    
    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem?.button {
            button.title = "🩰"
            button.toolTip = "GrokSyd - Your dancing companion"
        }
        
        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: "💃 Make her dance!", action: #selector(forceDance), keyEquivalent: "d"))
        menu.addItem(NSMenuItem(title: "🚶 Roam freely", action: #selector(forceRoam), keyEquivalent: "r"))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Hide for now", action: #selector(hideCompanion), keyEquivalent: "h"))
        menu.addItem(NSMenuItem(title: "Show", action: #selector(showCompanion), keyEquivalent: ""))
        menu.addItem(NSMenuItem.separator())
        menu.addItem(NSMenuItem(title: "Quit Syd", action: #selector(quit), keyEquivalent: "q"))
        
        statusItem?.menu = menu
    }
    
    @objc private func forceDance() {
        switchToState(.dancing)
        showSpeechBubble(getRandomPunchline())
        // stay dancing a while
        DispatchQueue.main.asyncAfter(deadline: .now() + 6) { [weak self] in
            if self?.state == .dancing { self?.switchToState(.idle) }
        }
    }
    
    @objc private func forceRoam() {
        switchToState(.walkingRight)
        showSpeechBubble(getRandomPunchline())
    }
    
    @objc private func hideCompanion() {
        window.orderOut(nil)
    }
    
    @objc private func showCompanion() {
        window.orderFrontRegardless()
    }
    
    @objc private func quit() {
        NSApp.terminate(nil)
    }
    
    private func startMovementLoop() {
        moveTimer?.invalidate()
        let timer = Timer(timeInterval: movementInterval, repeats: true) { [weak self] _ in
            self?.updatePositionAndBehavior()
        }
        RunLoop.main.add(timer, forMode: .common)
        moveTimer = timer
    }
    
    private func startCLICheckLoop() {
        cliCheckTimer?.invalidate()
        cliCheckTimer = Timer.scheduledTimer(withTimeInterval: 4.0, repeats: true) { [weak self] _ in
            self?.updateCLIStatus()
        }
        // Delay initial check to not block launch UI
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            self?.updateCLIStatus()
        }
    }
    
    private func updateCLIStatus() {
        let wasActive = isCLIActive
        isCLIActive = isGrokBuildCLIRunning()
        
        if isCLIActive && !wasActive {
            // CLI just became active -> get excited
            switchToState(.dancing)
            showRandomBubble()
            
            // After a dance, go back to roaming near dock with more energy
            DispatchQueue.main.asyncAfter(deadline: .now() + 7.0) { [weak self] in
                guard let self = self, self.isCLIActive else { return }
                if self.state == .dancing {
                    self.switchToState(.walkingRight)
                }
            }
        } else if !isCLIActive && wasActive {
            showRandomBubble()
            switchToState(.idle)
        }
        
        // When active, occasionally auto dance more
        if isCLIActive && Double.random(in: 0...1) < 0.25 && state != .dancing {
            // small chance to burst into dance
            DispatchQueue.main.asyncAfter(deadline: .now() + Double.random(in: 0...3)) { [weak self] in
                self?.switchToState(.dancing)
                DispatchQueue.main.asyncAfter(deadline: .now() + 5) {
                    if self?.state == .dancing { self?.switchToState(.idle) }
                }
            }
        }
    }
    
    private func isGrokBuildCLIRunning() -> Bool {
        // Check running processes for grok related (this CLI / build session)
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/ps")
        task.arguments = ["aux"]
        
        let pipe = Pipe()
        task.standardOutput = pipe
        
        do {
            try task.run()
            task.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            if let output = String(data: data, encoding: .utf8) {
                let lower = output.lowercased()
                // Look for common indicators: our binary name, "grok", "xai", the cli process name etc.
                if lower.contains("groksyd") || lower.contains("grok build") || lower.contains(" grok") || lower.contains("xai") {
                    return true
                }
            }
        } catch {
            // fallback simple shell
        }
        
        // Fallback pgrep style
        let pgTask = Process()
        pgTask.executableURL = URL(fileURLWithPath: "/usr/bin/pgrep")
        pgTask.arguments = ["-fi", "grok|xai|groksyd"]
        let pgPipe = Pipe()
        pgTask.standardOutput = pgPipe
        do {
            try pgTask.run()
            pgTask.waitUntilExit()
            let d = pgPipe.fileHandleForReading.readDataToEndOfFile()
            return d.count > 2 // some output
        } catch {
            return false
        }
    }
    
    private func updatePositionAndBehavior() {
        guard window.isVisible else { return }

        updatePolledDrag()
        
        let now = Date()
        if userDragging {
            // During active drag: do NOTHING. The OS drag or mouse move controls the position.
            return
        }
        
        if movementPausedUntil != nil && now < movementPausedUntil! {
            // Stationary mode after user drag/place: do NOTHING to the position.
            // The drag (or click) left it exactly where the user wanted. No bob/walk/correction at all.
            // (Just return so no setFrame happens from autonomous logic.)
            return
        }
        
        if movementPausedUntil != nil && now >= movementPausedUntil! {
            movementPausedUntil = nil
        }
        
        var frame = window.frame
        let screen = screenFrame
        let dockH = max(55, dockHeight)
        // Preserve the old movement speeds and behavior frequencies while rendering
        // at 60 Hz instead of the previous ~22 Hz.
        let legacyTickScale = CGFloat(movementInterval / 0.045)
        
        let targetBottomY = dockH + 8   // dance/walk "on" the taskbar/dock
        
        switch state {
        case .idle:
            // small bob
            frame.origin.y = targetBottomY + sin(CACurrentMediaTime() * 1.8) * 3
            // tiny chance to start walking
            if Double.random(in: 0...1) < 0.006 * Double(legacyTickScale) {
                switchToState(Bool.random() ? .walkingLeft : .walkingRight)
            }
            
        case .walkingLeft, .walkingRight:
            let speed: CGFloat = (isCLIActive ? 2.8 : 1.9) * legacyTickScale
            if state == .walkingRight {
                frame.origin.x += speed
                velocityX = speed
            } else {
                frame.origin.x -= speed
                velocityX = -speed
            }
            
            // Keep near dock line with slight sine bob for "walking on taskbar"
            frame.origin.y = targetBottomY + sin(CACurrentMediaTime() * 2.2) * 6
            
            // Screen edge bounce
            let charW = frame.width
            if frame.origin.x < screen.minX + 20 {
                switchToState(.walkingRight)
            }
            if frame.origin.x + charW > screen.maxX - 20 {
                switchToState(.walkingLeft)
            }
            
            // Occasionally stop walking and idle or dance
            if Double.random(in: 0...1) < 0.008 * Double(legacyTickScale) {
                switchToState(.idle)
            } else if Double.random(in: 0...1) < 0.04 * Double(legacyTickScale) {
                showRandomBubble()
            }
            
        case .dancing:
            // Stay mostly fixed near center of bottom (taskbar area), small bounce
            let centerX = screen.midX - frame.width / 2
            let easing = 1.0 - pow(1.0 - 0.08, legacyTickScale)
            frame.origin.x += (centerX - frame.origin.x) * easing
            frame.origin.y = targetBottomY + abs(sin(CACurrentMediaTime() * 3.5)) * 18 + (isCLIActive ? 6 : 0)
            
            // Randomly exit dancing if not forced by CLI
            if !isCLIActive && Double.random(in: 0...1) < 0.015 * Double(legacyTickScale) {
                switchToState(.idle)
            } else if Double.random(in: 0...1) < 0.03 * Double(legacyTickScale) {
                showRandomBubble()
            }
        }
        
        // Clamp to screen, keep on taskbar
        frame.origin.x = max(screen.minX + 5, min(frame.origin.x, screen.maxX - frame.width - 5))
        frame.origin.y = max(dockH - 5, min(frame.origin.y, screen.maxY - 300))
        
        window.setFrame(frame, display: true, animate: false)
    }

    private func updatePolledDrag() {
        let leftButtonDown = (NSEvent.pressedMouseButtons & 1) != 0
        let mouse = NSEvent.mouseLocation

        if leftButtonDown {
            if polledDragStartMouse == nil {
                guard window.frame.contains(mouse) else { return }
                polledDragStartMouse = mouse
                polledDragStartOrigin = window.frame.origin
                polledDragMoved = false
                userDragging = true
            }

            guard let startMouse = polledDragStartMouse,
                  let startOrigin = polledDragStartOrigin else { return }
            let dx = mouse.x - startMouse.x
            let dy = mouse.y - startMouse.y
            if abs(dx) > 2 || abs(dy) > 2 {
                polledDragMoved = true
            }
            window.setFrameOrigin(NSPoint(x: startOrigin.x + dx, y: startOrigin.y + dy))
            return
        }

        guard polledDragStartMouse != nil else { return }
        let didMove = polledDragMoved
        polledDragStartMouse = nil
        polledDragStartOrigin = nil
        polledDragMoved = false
        userDragging = false

        if didMove {
            movementPausedUntil = Date().addingTimeInterval(5 * 60)
            if state == .walkingLeft || state == .walkingRight {
                switchToState(.idle)
            }
        } else {
            triggerDanceBurst()
        }
    }
    
    private func switchToState(_ newState: CompanionState) {
        guard newState != state else { return }
        state = newState
        view.switchToState(newState)
        
        // Adjust animation speed feel for dance/walk
        // (timer is fixed but frames differ)
    }
    
    private func triggerDanceBurst() {
        let prev = state
        switchToState(.dancing)
        showSpeechBubble(randomDanceQuip())
        
        let duration = Double.random(in: 4.5...8)
        DispatchQueue.main.asyncAfter(deadline: .now() + duration) { [weak self] in
            guard let self = self else { return }
            if self.state == .dancing {
                self.switchToState(prev == .dancing ? .idle : prev)
            }
        }
    }
    
    private func getRandomPunchline() -> String {
        return catchPhrases.randomElement() ?? "Hey there, cutie~"
    }
    
    private func showRandomBubble() {
        let now = Date()
        if now.timeIntervalSince(lastSpeechTime) < 10 { return }
        guard window.isVisible else { return }
        
        let phrase = getRandomPunchline()
        showSpeechBubble(phrase)
        lastSpeechTime = now
    }
    
    private func scheduleNextBubble() {
        // Random time, but always at least 10s gap
        let delay = Double.random(in: 10...25)
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.showRandomBubble()
            self?.scheduleNextBubble()
        }
    }

    private func randomDanceQuip() -> String {
        return getRandomPunchline()
    }
    
    private func maybeDoRandomFunnyAction() {
        guard window.isVisible else { return }
        
        let roll = Double.random(in: 0...1)
        if roll < 0.25 {
            // occasional extra bubble (main random from scheduler)
            showRandomBubble()
        } else if roll < 0.55 && state != .dancing {
            // random mini dance
            switchToState(.dancing)
            showRandomBubble()
            DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) { [weak self] in
                if self?.state == .dancing { self?.switchToState(.idle) }
            }
        } else if state == .idle {
            // start roaming
            switchToState(Bool.random() ? .walkingLeft : .walkingRight)
        }
    }
    
    private func showSpeechBubble(_ text: String) {
        lastSpeechTime = Date()
        // Hide previous
        speechWindow?.orderOut(nil)
        speechTimer?.invalidate()
        
        let label = NSTextField(labelWithString: text)
        label.font = NSFont.systemFont(ofSize: 12, weight: .medium)
        label.textColor = .white
        label.backgroundColor = NSColor.black.withAlphaComponent(0.75)
        label.isBezeled = false
        label.drawsBackground = true
        label.alignment = .center
        label.maximumNumberOfLines = 3
        
        // Size to fit
        label.sizeToFit()
        let padding: CGFloat = 12
        let bubbleSize = NSSize(width: label.frame.width + padding * 2, height: label.frame.height + padding * 1.1)
        
        let bubbleWindow = NSWindow(
            contentRect: NSRect(origin: .zero, size: bubbleSize),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        bubbleWindow.isOpaque = false
        bubbleWindow.backgroundColor = .clear
        bubbleWindow.level = .floating
        bubbleWindow.hasShadow = false
        bubbleWindow.collectionBehavior = [.canJoinAllSpaces]
        
        let content = NSView(frame: NSRect(origin: .zero, size: bubbleSize))
        content.wantsLayer = true
        content.layer?.cornerRadius = 10
        content.layer?.backgroundColor = NSColor.black.withAlphaComponent(0.78).cgColor
        
        label.frame = NSRect(x: padding, y: padding * 0.45, width: bubbleSize.width - padding*2, height: label.frame.height)
        content.addSubview(label)
        
        bubbleWindow.contentView = content
        
        // Position above the companion
        let pos = window.frame
        let bubbleX = pos.midX - bubbleSize.width / 2
        let bubbleY = pos.maxY + 8
        bubbleWindow.setFrameOrigin(NSPoint(x: bubbleX, y: bubbleY))
        
        bubbleWindow.orderFrontRegardless()
        speechWindow = bubbleWindow
        
        // Fixed 3 seconds on screen
        speechTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: false) { [weak self] _ in
            self?.speechWindow?.orderOut(nil)
            self?.speechWindow = nil
        }
    }
    
    private func getRandomIdleQuip() -> String { "..." }

}

// MARK: - App Entry
class AppDelegate: NSObject, NSApplicationDelegate {
    var controller: CompanionController?
    
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Hide from dock / app switcher (reinforced by Info.plist LSUIElement)
        NSApp.setActivationPolicy(.accessory)
        
        controller = CompanionController()
        controller?.start()
        
        // Keep running
        print("GrokSyd Companion started. Use the menu bar icon 🩰 to control.")
    }
    
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }
}

// Bootstrap
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate

// No main menu needed for agent app

app.run()

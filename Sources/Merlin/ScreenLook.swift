import AppKit

/// When a chat looks at your screen again. It never watches: it takes one picture, after you press Return, and only when your
/// message can be about the screen and the screen has changed. Claude can also ask for a picture itself (`tag`).
enum ScreenLook {
    /// What Claude writes, and nothing else, when it can't answer without your screen. It is never shown.
    static let tag = "<look/>"
    static let rule = "If their message is about something on their screen that you have not been shown, reply with only \(tag) and nothing else: \(AppName.shown) then sends you a picture of the screen as it is now, and you answer. Never write it for anything you can answer without the screen, and never mention it."
    /// Goes with a new picture.
    static let note = "(The last attached image is my screen as it is now. Use it only if my message is about it.)"
    /// Answers `tag`.
    static let here = "(This is my screen now. Answer my last message.)", none = "(I can't show you my screen now. Answer my last message without it, or say in one sentence what you need.)"

    /// Your settings and the app in front decide first: "Off", no permission, or an app that is never looked at (password managers).
    static func allowed(_ mode: ScreenContext, front: String?, excluded: Set<String> = Settings.shared.excludedBundleIDs) -> Bool {
        mode != .off && !(front.map(excluded.contains) ?? false)
    }

    /// You wrote it yourself, and it is no greeting: a button's fixed text never leads to a picture.
    static func typed(_ prompt: String) -> Bool {
        !(Router.isSmallTalk(prompt) || Router.isFixedTask(prompt) || prompt == Prompts.deeper || prompt == Prompts.emptySubmit || prompt == TeachingStyle.biggerHint || Prompts.chips.contains { $0.prompt == prompt })
    }

    /// Can this message be about the screen? `blank`: nothing is highlighted, so "this" can only be what is on the screen or in the chat.
    static func mayNeed(_ prompt: String, blank: Bool, hasAttachments: Bool) -> Bool {
        guard typed(prompt) else { return false }
        if Router.needsScreen(prompt) || sure.matches(prompt) { return true }
        return blank && !hasAttachments && pointing.matches(prompt)
    }

    private static let sure = Router.Words(#"""
        \b(?:my (?:screen|answer|work|working|solution|essay|code|graph|attempt)|(?:next|this|that|last) (?:question|problem|exercise|page|slide|one)|question \d+|number \d+
        |is (?:it|this|that) right|did i|have i|look (?:at|again)|can you see|do you see|what about now|i (?:changed|fixed|wrote|finished|did) )
        """#)
    private static let pointing = Router.Words(#"\b(?:this|these|here|now)\b"#)

    /// The two pictures differ in more than the clock and a blinking cursor.
    static func changed(_ old: Data?, _ new: Data) -> Bool {
        guard let old, let a = cells(old), let b = cells(new) else { return true }
        return zip(a, b).filter { abs(Int($0) - Int($1)) > 9 }.count >= 3
    }

    private static let across = 128, down = 80
    /// A small grey copy without the menu bar.
    private static func cells(_ jpeg: Data) -> [UInt8]? {
        guard let source = CGImageSourceCreateWithData(jpeg as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceThumbnailMaxPixelSize: 512] as CFDictionary),
              let small = CGContext(data: nil, width: across, height: down, bitsPerComponent: 8, bytesPerRow: across, space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return nil }
        small.interpolationQuality = .medium
        small.draw(image, in: CGRect(x: 0, y: 0, width: across, height: down))
        guard let data = small.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
        return Array(UnsafeBufferPointer(start: data + across * 4, count: across * (down - 4)))
    }
}

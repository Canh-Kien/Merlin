import AppKit

/// The one word a chat shows in the slim dock. Pure and quick: it reads the title only, with no model and no language tools.
enum DockWord {
    static let font = NSFont.merlin(12, .medium)
    /// Room for a word in a box, before the text is made a little smaller (`smallest`) to fit.
    static let room: CGFloat = 54
    static let smallest: CGFloat = 0.85

    static func fits(_ word: String) -> Bool {
        (word as NSString).size(withAttributes: [.font: font]).width <= room / smallest
    }

    /// The first word that says what the chat is about. A long one gives way to a later one that fits, and is cut with … only
    /// when no other word is left.
    static func pick(_ title: String, fits: (String) -> Bool = fits) -> String {
        let all = title.prefix(300).split(whereSeparator: { $0.isWhitespace || "/|,;:()[]{}<>=".contains($0) }).map { trim(String($0)) }.filter { !$0.isEmpty }
        let telling = all.filter { !small.contains(plain($0)) && isWord($0) }
        // (A short later word such as "map" says less than the start of the long one.)
        let word = telling.first.map { first in
            fits(shown(first)) ? first : telling.dropFirst().first { $0.count >= 4 && fits(shown($0)) } ?? first
        } ?? all.first(where: isWord) ?? all.first ?? ""
        return word.isEmpty ? "Chat" : cut(shown(word), fits: fits)
    }

    /// Without quotes, full stops and the like at its ends ("C++" and "C#" keep theirs), and without a final 's.
    private static func trim(_ word: String) -> String {
        var w = word.trimmingCharacters(in: CharacterSet(charactersIn: "\"'`“”‘’«».,!?…*_~-–—$^\\"))
        for end in ["'s", "’s"] where w.hasSuffix(end) { w.removeLast(2) }
        return w
    }

    private static func plain(_ word: String) -> String { word.lowercased().replacingOccurrences(of: "’", with: "'") }

    /// Two characters or more, with a letter in them. (One Chinese or Japanese character is a word too.)
    private static func isWord(_ word: String) -> Bool {
        word.contains(where: \.isLetter) && (word.count > 1 || word.unicodeScalars.allSatisfy { $0.value >= 0x2E80 })
    }

    /// With a capital, unless it has its own ("iPhone", "mRNA").
    private static func shown(_ word: String) -> String {
        word.contains(where: \.isUppercase) ? word : word.prefix(1).uppercased() + word.dropFirst()
    }

    private static func cut(_ word: String, fits: (String) -> Bool) -> String {
        guard !fits(word) else { return word }
        var w = word
        while w.count > 1, !fits(w + "…") { w.removeLast() }
        return w + "…"
    }

    /// Words that do not say what a chat is about: small words, question words, what you ask Claude to do, and what every
    /// question has ("difference", "example"). The Russian ones are there because questions come in Russian too.
    private static let small = Set("""
        a an the this that these those it its i i'm me my we us our you your he she they them their his her one ones
        and or but if so as at by for from in into of off on onto out over per to up via with within without about above after
        again against all also any around because before behind below beneath beside between both down during each either else
        every few here how how's however just least less like many more most much neither no nor not now only other others own
        same several some still such than then there though through too under until upon very versus vs when where whether which
        while who whom whose why what what's yet across along among toward towards
        am is are was were be been being isn't aren't wasn't do does did don't doesn't didn't done doing have has had having can
        can't cannot could couldn't may might must shall should shouldn't will would wouldn't won't let let's
        explain explains explained explaining explanation describe define definition tell show give gives write writing rewrite
        make makes making made find finding solve solving calculate compute work works working help understand understanding learn
        learning know need needs needed want get gets getting got go goes going use uses used using say says said mean means meaning
        meant think see look compare comparing discuss outline summarise summarize summary translate translation check checking
        create draw put take takes keep come comes happen happens happened cause causes become becomes becoming
        difference differences different example examples question questions answer answers problem problems way ways thing things
        kind kinds type types part parts step steps word words number numbers point points basic basics simple simply easy better
        best good bad new old first second third last next main key quick quickly real really exactly actually please thanks hi
        hello hey chat snip untitled okay ok yes
        и в во на с со к ко о об от до за из по у а но или не ни что как почему зачем где когда кто чем чему это эта этот эти то
        та тот для при без под над между ли же бы я ты он она мы вы они мой мне меня его её их есть быть был была было такое
        такой какой какая какие объясни расскажи напиши значит
        """.split(whereSeparator: \.isWhitespace).map(String.init))
}

import Foundation

// MARK: - WakePhrase tests (pure functions, no concurrency)

@main
enum WakePhraseTests {

    static var failures = 0

    static func main() {
        // MARK: split — should match

        // Basic wake phrases (no command)
        checkMatch("ok bobi",              WakePhrase.split("ok bobi"),              cmd: "")
        checkMatch("OK BOBI",              WakePhrase.split("OK BOBI"),              cmd: "")
        checkMatch("okay bobi",            WakePhrase.split("okay bobi"),            cmd: "")
        checkMatch("ok bobby",               WakePhrase.split("ok bobby"),               cmd: "")
        checkMatch("ok bo bi",               WakePhrase.split("ok bo bi"),               cmd: "")
        checkMatch("OK 啵比",                WakePhrase.split("OK 啵比"),                cmd: "")
        checkMatch("ok 波比 加个待办",          WakePhrase.split("ok 波比 加个待办"),          cmd: "加个待办")
        checkMatch("hey bobi",             WakePhrase.split("hey bobi"),             cmd: "")
        checkMatch("Hey Bobi",             WakePhrase.split("Hey Bobi"),             cmd: "")

        // Command extracted from original text (casing/punctuation preserved)
        checkMatch("Okay, Bobi, ajoute GitHub",
                   WakePhrase.split("Okay, Bobi, ajoute GitHub"),             cmd: "ajoute GitHub")
        checkMatch("ok boby add github",
                   WakePhrase.split("ok boby add github"),                    cmd: "add github")
        checkMatch("ok bobi ouvre figma",
                   WakePhrase.split("ok bobi ouvre figma"),                   cmd: "ouvre figma")

        // Apostrophes, hyphens and accents preserved in command
        checkMatch("OK Bobi, mets l'album de Daft Punk",
                   WakePhrase.split("OK Bobi, mets l'album de Daft Punk"),   cmd: "mets l'album de Daft Punk")
        checkMatch("ok bobi qu'est-ce que fait Claude ?",
                   WakePhrase.split("ok bobi qu'est-ce que fait Claude ?"),  cmd: "qu'est-ce que fait Claude ?")

        // Wake anywhere in transcript (word-boundary search)
        checkMatch("euh ok bobi mets de la musique",
                   WakePhrase.split("euh ok bobi mets de la musique"),        cmd: "mets de la musique")
        checkMatch("la chanson dit ok bobi",
                   WakePhrase.split("la chanson dit ok bobi"),                cmd: "") // accepted false positive

        // LAST occurrence wins
        checkMatch("ok bobi search ok bobi play music",
                   WakePhrase.split("ok bobi search ok bobi play music"),   cmd: "play music")

        // Partial word-by-word delivery
        checkNoMatch("ok alone",             WakePhrase.split("ok"))
        checkMatch("ok bobi partial",      WakePhrase.split("ok bobi"),              cmd: "")
        checkMatch("ok bobi with more",    WakePhrase.split("ok bobi mets"),         cmd: "mets")

        // MARK: split — should NOT match
        checkNoMatch("standalone bobi",    WakePhrase.split("bobi"))
        checkNoMatch("standalone BOBI",    WakePhrase.split("BOBI"))
        checkNoMatch("partial bobi ça va", WakePhrase.split("bobi ça va"))
        checkNoMatch("bobi comment",       WakePhrase.split("bobi comment tu vas"))
        checkNoMatch("ok google",            WakePhrase.split("ok google"))
        checkNoMatch("hey siri",             WakePhrase.split("hey siri"))
        checkNoMatch("okkkk bobi",         WakePhrase.split("okkkk bobi"))
        checkNoMatch("empty",                WakePhrase.split(""))

        // Summary
        if failures == 0 { print("\n\(total)/\(total) tests passed.") }
        else { print("\n\(failures) test(s) FAILED."); exit(1) }
    }

    static var total = 0

    static func checkMatch(_ label: String, _ r: WakePhrase.SplitResult, cmd: String) {
        total += 1
        if !r.matched {
            print("✗  \(label) — expected match, got no match"); failures += 1; return
        }
        if r.command != cmd {
            print("✗  \(label) — matched ✓ but command \"\(r.command)\" ≠ \"\(cmd)\""); failures += 1; return
        }
        print("✓  \(label)")
    }

    static func checkNoMatch(_ label: String, _ r: WakePhrase.SplitResult) {
        total += 1
        if r.matched { print("✗  \(label) — expected no match, got matched (cmd: \"\(r.command)\")"); failures += 1 }
        else         { print("✓  \(label)") }
    }
}

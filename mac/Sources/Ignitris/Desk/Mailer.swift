import AppKit
import IgnitrisCore

/// Sends one email at a time through Mail, the app that comes with the Mac, from the gym's own address there. Ignitris
/// never sees a password. macOS asks the person once whether Ignitris may use Mail. Nothing is read: the permission in
/// Ignitris.entitlements covers writing and sending a message and nothing else in Mail.
@MainActor
final class Mailer {
    struct Failure: Error { let number: Int; let message: String }
    /// In place of Mail while the app is clicked through on practice data.
    static var standIn: ((_ to: String, _ from: String, _ subject: String, _ text: String) throws -> Void)?

    func send(_ l: GymDesk.Letter, settings s: DailySettings, to: String? = nil) async throws {
        // Practice data and pictures never send, whatever asks them to. The click test has a stand-in for Mail.
        if AppModel.isPreview, let standIn = Self.standIn {
            try standIn(to ?? l.person.email, Self.from(l.person, s), l.subject, l.body + "\n\n" + DailyWords.foot(s))
            return
        }
        guard !AppModel.isPreview else { throw Failure(number: 0, message: "Ignitris is running on practice data, so nothing was sent.") }
        let source = Self.script(to: to ?? l.person.email, name: l.person.name, from: Self.from(l.person, s), subject: l.subject, body: l.body + "\n\n" + DailyWords.foot(s))
        guard let script = NSAppleScript(source: source) else { throw Failure(number: 0, message: "The message couldn’t be put together.") }
        var error: NSDictionary?
        let answer = script.executeAndReturnError(&error)
        if let error {
            throw Failure(number: error[NSAppleScript.errorNumber] as? Int ?? 0, message: error[NSAppleScript.errorMessage] as? String ?? "")
        }
        guard answer.booleanValue else { throw Failure(number: 1, message: "Mail didn’t take the message.") }
    }

    /// "Dana at Riverside Strength <hello@riversidestrength.com>"
    static func from(_ p: DailyPerson, _ s: DailySettings) -> String {
        let who = DailyWords.signer(p, s)
        let name = (who.isEmpty ? s.gym : "\(who) at \(s.gym)").filter { !"<>\"".contains($0) }
        return "\(name) <\(s.from.trimmed)>"
    }

    static func script(to: String, name: String, from: String, subject: String, body: String) -> String {
        """
        with timeout of 60 seconds
            tell application id "com.apple.mail"
                set m to make new outgoing message with properties {subject:\(quoted(subject)), content:\(quoted(body)), visible:false, sender:\(quoted(from))}
                tell m to make new to recipient at end of to recipients with properties {name:\(quoted(name)), address:\(quoted(to))}
                return send m
            end tell
        end timeout
        """
    }

    /// A text as AppleScript writes one. Nothing in a name or a message can end the text early and become a command.
    static func quoted(_ s: String) -> String {
        var out = "\""
        for c in s.replacingOccurrences(of: "\r\n", with: "\n") {
            switch c {
            case "\\": out += "\\\\"
            case "\"": out += "\\\""
            case "\n", "\r", "\u{2028}", "\u{2029}": out += "\\n"
            case "\t": out += "\\t"
            default: out.append(c)
            }
        }
        return out + "\""
    }

    /// Mail was asked, and never said yes or no.
    static func mayHaveGone(_ error: Error) -> Bool { [-1712, -609].contains((error as? Failure)?.number ?? 0) }

    static func stuck(_ error: Error, first: String, perhaps: [String]? = nil) -> GymDesk.Stuck {
        guard let f = error as? Failure else { return GymDesk.Stuck(title: "Not sent", text: error.localizedDescription) }
        switch f.number {
        case -1743, -10004:
            return GymDesk.Stuck(title: "Ignitris isn’t allowed to use Mail yet", text: "In System Settings, under Privacy & Security, Automation, turn on Mail for Ignitris. Then press Send again.", settings: true)
        case -1712, -609:
            return GymDesk.Stuck(title: "Mail didn’t say whether it went", text: perhaps == nil ? "Open Mail and look in Sent for \(first)." : "We’ve marked \(first) as sent, so nobody gets it twice. Look in Sent in Mail to be sure.", perhaps: perhaps)
        case -600, -10810, -10814:
            return GymDesk.Stuck(title: "Mail didn’t open", text: "Open Mail yourself and check your gym’s address is set up there. Then press Send again.")
        default:
            return GymDesk.Stuck(title: "The email to \(first) didn’t go", text: "Open Mail and check your gym’s address is set up there. \(f.message)")
        }
    }

    static func openAutomationSettings() {
        if let u = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") { NSWorkspace.shared.open(u) }
    }

    /// The message in the person's own email program, for them to send there.
    static func openOwn(_ l: GymDesk.Letter, settings s: DailySettings) -> Bool {
        guard !AppModel.isPreview, let u = ownURL(l, settings: s) else { return AppModel.isPreview }
        return NSWorkspace.shared.open(u)
    }

    static func ownURL(_ l: GymDesk.Letter, settings s: DailySettings) -> URL? {
        // Only letters, numbers and a few marks go as they are: "&" or "+" in a message would otherwise cut it short.
        let plain = CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")
        func enc(_ t: String) -> String { t.addingPercentEncoding(withAllowedCharacters: plain) ?? "" }
        let body = (l.body + "\n\n" + DailyWords.foot(s)).replacingOccurrences(of: "\n", with: "\r\n")
        let to = l.person.email.addingPercentEncoding(withAllowedCharacters: plain.union(CharacterSet(charactersIn: "@"))) ?? ""
        return URL(string: "mailto:\(to)?subject=\(enc(l.subject))&body=\(enc(body))")
    }
}

// Receives "open" / "closed" from background.js and tells the Mac (Sources/Tell.swift).
// The extension keeps its own copy of the Mac's key: it gets it from its first message at home.
import SafariServices

final class SafariWebExtensionHandler: NSObject, NSExtensionRequestHandling {
    func beginRequest(with context: NSExtensionContext) {
        let item = context.inputItems.first as? NSExtensionItem
        let message = item?.userInfo?[SFExtensionMessageKey] as? [String: Any]
        guard let state = message?["state"] as? String, state == "open" || state == "closed" else {
            return context.completeRequest(returningItems: nil)
        }
        Task {
            let line = await tellMac(state, from: "safari")
            let reply = NSExtensionItem()
            reply.userInfo = [SFExtensionMessageKey: ["line": line]]
            context.completeRequest(returningItems: [reply])
        }
    }
}

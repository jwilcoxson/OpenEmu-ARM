import Foundation

/// Calls a closure on the main queue when a string key path changes. For the plug-in classes, whose
/// `allPlugins` is observed on the class itself, which Swift's typed `observe` can't express.
final class KeyValueObserver: NSObject {
    
    private let object: NSObject
    private let keyPath: String
    private let handler: () -> Void
    
    init(_ object: AnyObject, keyPath: String, handler: @escaping () -> Void) {
        self.object = unsafeBitCast(object, to: NSObject.self)
        self.keyPath = keyPath
        self.handler = handler
        super.init()
        self.object.addObserver(self, forKeyPath: keyPath, options: [], context: nil)
    }
    
    deinit {
        object.removeObserver(self, forKeyPath: keyPath)
    }
    
    override func observeValue(forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        DispatchQueue.main.async(execute: handler)
    }
}

/// Keeps notification observers alive for as long as their owner.
final class NotificationTokens {
    
    private var tokens: [NSObjectProtocol] = []
    
    func observe(_ name: Notification.Name, object: Any? = nil, handler: @escaping (Notification) -> Void) {
        tokens.append(NotificationCenter.default.addObserver(forName: name, object: object, queue: .main, using: handler))
    }
    
    deinit {
        tokens.forEach(NotificationCenter.default.removeObserver)
    }
}

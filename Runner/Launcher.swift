import UIKit

// The Home Screen doesn't provide XCTest or a developer tunnel. Only a
// Mac-initiated test session may load the test bundle and start its listener.
@main
final class Launcher: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication,
                     configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: session.role)
        config.delegateClass = PhoneScene.self
        return config
    }
}

final class PhoneScene: UIResponder, UIWindowSceneDelegate {
    private var panel: Panel?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        let env = ProcessInfo.processInfo.environment
        guard let token = env["VASISTAS_TOKEN"], token.count >= 32,
              env["VASISTAS_PORT"] != nil else {
            panel = Panel(online: false, scene: scene)
            return
        }
        RunLoop.main.perform {
            guard let framework = dlopen("@rpath/XCTest.framework/XCTest", RTLD_NOW),
                  let entry = dlsym(framework, "_XCTestMain") else {
                NSLog("VASISTAS_XCTEST_UNAVAILABLE")
                self.panel = Panel(online: false, scene: scene)
                return
            }
            typealias TestMain = @convention(c) (UnsafeRawPointer?) -> Void
            unsafeBitCast(entry, to: TestMain.self)(nil)
        }
    }
}

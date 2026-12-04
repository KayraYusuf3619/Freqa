import UIKit

class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = (scene as? UIWindowScene) else { return }
        FreqaTheme.configureGlobalAppearance()
        let window = UIWindow(windowScene: windowScene)
        window.backgroundColor = FreqaTheme.canvas
        window.overrideUserInterfaceStyle = AudioSettingsManager.shared.preferredInterfaceStyle
        let gateVC = PublikGateViewController()
        gateVC.onSignedIn = { [weak window] in
            guard let window = window else { return }
            let mainVC = MainTabBarController()
            UIView.transition(with: window, duration: 0.28, options: .transitionCrossDissolve) {
                window.rootViewController = mainVC
            }
        }
        window.rootViewController = gateVC
        window.makeKeyAndVisible()
        self.window = window
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        // Allow opening local audio files directly from iOS Files app
        guard let url = URLContexts.first?.url else { return }
        if let imported = LibraryStore.shared.importLocalAudioFile(from: url) {
            HiddenPlayerManager.shared.play(song: imported, inQueue: [imported], contextName: "Local Files")
        }
    }
}

import UIKit
import SwiftUI
import AVFoundation

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback)
        try? AVAudioSession.sharedInstance().setActive(true)
        application.isIdleTimerDisabled = true
        GamepadInput.shared.start()
        return true
    }

    func application(
        _ application: UIApplication,
        configurationForConnecting connectingSceneSession: UISceneSession,
        options: UIScene.ConnectionOptions
    ) -> UISceneConfiguration {
        let config = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        if connectingSceneSession.role == .windowExternalDisplayNonInteractive {
            config.delegateClass = ExternalSceneDelegate.self
        } else {
            config.delegateClass = PhoneSceneDelegate.self
        }
        return config
    }
}

/// The phone window: the full UI when no monitor is connected, a standby/settings page otherwise.
@objc(PadioPhoneSceneDelegate)
final class PhoneSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        // Render at the monitor's highest mode with no overscan scaling; the default can be a low-res mode.
        let screen = windowScene.screen
        if let best = screen.availableModes.max(by: { $0.size.width * $0.size.height < $1.size.width * $1.size.height }) {
            screen.currentMode = best
        }
        screen.overscanCompensation = .none
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = PhoneHostController()
        window.makeKeyAndVisible()
        self.window = window
    }
}

final class PhoneHostController: UIHostingController<PhoneRoot> {
    private var registration: Any?

    init() {
        super.init(rootView: PhoneRoot())
    }

    @MainActor required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
#if PADIO_SCENE_ACCESSORY
        // iOS 27+ only connects the external-display scene once an accessory is registered.
        if #available(iOS 27.0, *) {
            let configuration = UISceneConfiguration()
            configuration.delegateClass = ExternalSceneDelegate.self
            registration = registerSceneAccessory(
                UISceneAccessory.externalNonInteractive(sceneConfiguration: configuration)
            )
        }
#endif
    }
}

/// The monitor: always shows the full controller UI.
@objc(PadioExternalSceneDelegate)
final class ExternalSceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        // Render at the monitor's highest mode with no overscan scaling; the default can be a low-res mode.
        let screen = windowScene.screen
        if let best = screen.availableModes.max(by: { $0.size.width * $0.size.height < $1.size.width * $1.size.height }) {
            screen.currentMode = best
        }
        screen.overscanCompensation = .none
        let window = UIWindow(windowScene: windowScene)
        let host = UIHostingController(rootView: RootView().environmentObject(AppState.shared))
        host.view.backgroundColor = .black
        host.view.contentScaleFactor = screen.nativeScale
        window.rootViewController = host
        window.isHidden = false
        AppState.shared.externalResolution = "\(Int(screen.currentMode?.size.width ?? 0))×\(Int(screen.currentMode?.size.height ?? 0)) @\(screen.nativeScale)x"
        self.window = window
        AppState.shared.externalConnected = true
    }

    func sceneDidDisconnect(_ scene: UIScene) {
        window = nil
        AppState.shared.externalConnected = false
    }
}

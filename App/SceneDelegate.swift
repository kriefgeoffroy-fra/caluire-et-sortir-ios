import UIKit
import WidgetKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene,
               willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let windowScene = scene as? UIWindowScene else { return }
        let window = UIWindow(windowScene: windowScene)
        window.rootViewController = VueAgenda()
        window.makeKeyAndVisible()
        self.window = window
        // appli lancée par un lien du site ou par une adresse caluireetsortir://
        for activite in connectionOptions.userActivities { suivre(activite) }
        if let contexte = connectionOptions.urlContexts.first { Navigation.ouvrirLienAppli(contexte.url) }
    }

    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        suivre(userActivity)
    }

    func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        if let contexte = URLContexts.first { Navigation.ouvrirLienAppli(contexte.url) }
    }

    /// Retour dans l'appli : les notifications ont pu être coupées ou rallumées dans les Réglages.
    func sceneWillEnterForeground(_ scene: UIScene) {
        Notifications.partage.permission { etat in Navigation.vue?.permissionChangee(etat) }
    }

    /// L'appli est au premier plan : la carte demandée par le bouton « Itinéraire » d'un rappel peut s'ouvrir.
    func sceneDidBecomeActive(_ scene: UIScene) {
        Navigation.appliActive()
    }

    /// L'appli quittée : le widget de l'écran d'accueil se refait (rappels posés ou retirés, rendez-vous du jour).
    func sceneDidEnterBackground(_ scene: UIScene) {
        WidgetCenter.shared.reloadAllTimelines()
    }

    private func suivre(_ activite: NSUserActivity) {
        guard activite.activityType == NSUserActivityTypeBrowsingWeb, let url = activite.webpageURL else { return }
        Navigation.ouvrir(url.absoluteString)
    }
}

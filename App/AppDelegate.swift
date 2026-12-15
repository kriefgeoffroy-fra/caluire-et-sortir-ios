import UIKit
import UserNotifications

/// Caluire-et-Sortir sur iPhone : la page de caluire-et-sortir.fr, avec autour ce que l'iPhone sait faire
/// (notifications passées par Apple, agenda du téléphone, partage, liens ouverts sans quitter l'appli).
@main
final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // avant la fin du lancement : une notification touchée appli fermée arrive par ce délégué
        UNUserNotificationCenter.current().delegate = self
        Notifications.partage.relancerSiAutorise()
        #if DEBUG
        // essai du simulateur : -essai jeton demande un jeton à Apple sans autorisation (le journal dit s'il arrive)
        if UserDefaults.standard.string(forKey: "essai") == "jeton" {
            application.registerForRemoteNotifications()
        }
        #endif
        return true
    }

    func application(_ application: UIApplication,
                     configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: "Défaut", sessionRole: connectingSceneSession.role)
        configuration.delegateClass = SceneDelegate.self
        return configuration
    }

    // MARK: le jeton d'Apple, qui sert d'adresse pour les notifications

    func application(_ application: UIApplication,
                     didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Notifications.partage.jetonRecu(deviceToken)
    }

    func application(_ application: UIApplication,
                     didFailToRegisterForRemoteNotificationsWithError error: Error) {
        Notifications.partage.jetonRefuse(error)
    }

    // MARK: les notifications reçues

    /// Appli ouverte : la notification s'affiche quand même.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .list, .sound])
    }

    /// Notification touchée : la page s'ouvre sur le rendez-vous, comme dans le navigateur (champ url du serveur).
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        if let adresse = response.notification.request.content.userInfo["url"] as? String {
            Navigation.ouvrir(adresse)
        }
        completionHandler()
    }
}

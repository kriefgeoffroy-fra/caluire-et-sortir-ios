import UIKit
import UserNotifications

/// « On sort » sur iPhone : la page de onsorta.fr/appli, avec autour ce que l'iPhone sait faire
/// (notifications passées par Apple, agenda du téléphone, partage, liens ouverts sans quitter l'appli).
@main
final class AppDelegate: UIResponder, UIApplicationDelegate, UNUserNotificationCenterDelegate {

    func application(_ application: UIApplication,
                     didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // avant la fin du lancement : une notification touchée appli fermée arrive par ce délégué
        UNUserNotificationCenter.current().delegate = self
        if Appli.notifications {
            Notifications.partage.poserBoutons()
            Notifications.partage.relancerSiAutorise()
        }
        #if DEBUG
        let essai = UserDefaults.standard.string(forKey: "essai") ?? ""
        // essai du simulateur : -essai jeton demande un jeton à Apple sans autorisation (le journal dit s'il arrive)
        if essai == "jeton" {
            application.registerForRemoteNotifications()
        }
        // -essai autoriser : la question d'iOS sur les notifications, sans passer par la page (outils/essai-rappels)
        if essai == "autoriser" {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge]) { _, _ in }
        }
        // -essai bouton:agenda:<identifiant> ou bouton:itineraire:<identifiant> : le bouton d'un rappel touché appli fermée
        if essai.hasPrefix("bouton:") {
            Notifications.partage.essaiBouton(String(essai.dropFirst(7)))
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

    /// Notification touchée : la page s'ouvre sur le rendez-vous, comme dans le navigateur (champ url du serveur). L'un
    /// de ses boutons, « Itinéraire » ou « Agenda » : la carte ou la fiche d'ajout de Calendrier s'ouvre ensuite.
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                didReceive response: UNNotificationResponse,
                                withCompletionHandler completionHandler: @escaping () -> Void) {
        Notifications.partage.touchee(bouton: response.actionIdentifier,
                                      message: response.notification.request.content.userInfo)
        completionHandler()
    }
}

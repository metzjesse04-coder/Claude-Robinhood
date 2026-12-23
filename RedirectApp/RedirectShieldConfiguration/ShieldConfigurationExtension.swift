import ManagedSettings
import ManagedSettingsUI
import UIKit

/// Draws the screen iOS shows over a blocked app or website.
///
/// Apple only allows an icon, a title, a subtitle and two buttons here, so the
/// full intercept (amount picker, projection) lives in the main app. The shield's
/// primary button hands off to it via ShieldActionExtension.
final class ShieldConfigurationExtension: ShieldConfigurationDataSource {

    override func configuration(shielding application: Application) -> ShieldConfiguration {
        makeConfiguration()
    }

    override func configuration(shielding application: Application,
                                in category: ActivityCategory) -> ShieldConfiguration {
        makeConfiguration()
    }

    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration {
        makeConfiguration()
    }

    override func configuration(shielding webDomain: WebDomain,
                                in category: ActivityCategory) -> ShieldConfiguration {
        makeConfiguration()
    }

    private func makeConfiguration() -> ShieldConfiguration {
        let store = SharedStore.shared
        let days = store.streakDays
        let streakLine: String
        switch days {
        case 0: streakLine = "This urge will pass. You don't have to act on it."
        case 1: streakLine = "You've gone 1 day without betting. Keep it going."
        default: streakLine = "You've gone \(days) days without betting. Keep it going."
        }

        let ink = UIColor(red: 0.078, green: 0.125, blue: 0.102, alpha: 1)   // #14201A
        let mint = UIColor(red: 0.498, green: 0.827, blue: 0.714, alpha: 1)  // #7FD3B6
        let muted = UIColor(red: 0.725, green: 0.780, blue: 0.753, alpha: 1) // #B9C7C0

        return ShieldConfiguration(
            backgroundBlurStyle: .systemUltraThinMaterialDark,
            backgroundColor: ink,
            icon: UIImage(systemName: "lock.fill")?
                .withTintColor(mint, renderingMode: .alwaysOriginal),
            title: ShieldConfiguration.Label(text: "Don't bet. Put it in Redirect instead.", color: .white),
            subtitle: ShieldConfiguration.Label(
                text: store.reasons.first.map { "Remember why: “\($0)”\n\n\(streakLine)" }
                    ?? "\(streakLine) Tap below and we'll help you save the money instead.",
                color: muted
            ),
            primaryButtonLabel: ShieldConfiguration.Label(text: "Save it in Redirect", color: ink),
            primaryButtonBackgroundColor: mint,
            secondaryButtonLabel: ShieldConfiguration.Label(text: "Close", color: .white)
        )
    }
}

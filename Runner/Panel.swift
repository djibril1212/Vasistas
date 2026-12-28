import UIKit

/// What the Vasistas app shows on the phone: that a Mac can see it, and a way to stop that.
/// The stop can only be lifted here, on the phone.
final class Panel: NSObject {
    private let window: UIWindow
    private let first = UILabel()
    private let second = UILabel()
    private let detail = UILabel()
    private let button = UIButton(type: .system)

    static var stopped: Bool {
        get { UserDefaults.standard.bool(forKey: "stopped") }
        set { UserDefaults.standard.set(newValue, forKey: "stopped") }
    }

    private let online: Bool

    init(online: Bool = true, scene: UIWindowScene? = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first) {
        self.online = online
        window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: UIScreen.main.bounds)
        super.init()
        let controller = UIViewController()
        let view = controller.view!
        view.backgroundColor = .black
        window.overrideUserInterfaceStyle = .dark
        window.windowLevel = .alert + 1
        window.rootViewController = controller

        for label in [first, second] {
            label.font = UIFontMetrics(forTextStyle: .largeTitle)
                .scaledFont(for: .systemFont(ofSize: 34, weight: .medium))
            label.adjustsFontForContentSizeCategory = true
            label.numberOfLines = 0
        }
        first.textColor = .white
        second.textColor = UIColor(white: 0.62, alpha: 1)
        detail.font = .preferredFont(forTextStyle: .subheadline)
        detail.adjustsFontForContentSizeCategory = true
        detail.textColor = UIColor(white: 0.62, alpha: 1)
        detail.numberOfLines = 0
        button.addTarget(self, action: #selector(toggle), for: .primaryActionTriggered)

        let text = UIStackView(arrangedSubviews: [first, second, detail])
        text.axis = .vertical
        text.spacing = 2
        text.setCustomSpacing(18, after: second)
        for item in [text, button] as [UIView] {
            item.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(item)
        }
        let guide = view.layoutMarginsGuide
        NSLayoutConstraint.activate([
            text.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 8),
            text.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -8),
            text.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 48),
            button.leadingAnchor.constraint(equalTo: guide.leadingAnchor, constant: 8),
            button.trailingAnchor.constraint(equalTo: guide.trailingAnchor, constant: -8),
            button.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
            button.heightAnchor.constraint(greaterThanOrEqualToConstant: 54)
        ])
        refresh()
        window.makeKeyAndVisible()
    }

    @objc private func toggle() {
        Panel.stopped.toggle()
        refresh()
    }

    private func refresh() {
        let stopped = Panel.stopped
        first.text = stopped ? "Your Mac is" : "Your Mac can"
        second.text = stopped ? "locked out." : "see this iPhone."
        detail.text = stopped
            ? "Nothing on this iPhone can be seen or touched until you allow it here."
            : "Agents on your Mac can look at the screen and touch it. You can stop them here at any time."
        if !online && !stopped {
            first.text = "Vasistas is"
            second.text = "offline."
            detail.text = "Start a session on your Mac to connect. Opening this app never starts remote access."
        }
        var configuration = UIButton.Configuration.filled()
        configuration.title = stopped ? "Allow again" : "Stop access"
        configuration.baseBackgroundColor = stopped ? UIColor(white: 0.14, alpha: 1) : .white
        configuration.baseForegroundColor = stopped ? .white : .black
        configuration.cornerStyle = .capsule
        button.configuration = configuration
    }
}

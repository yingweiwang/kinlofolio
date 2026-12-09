import SwiftUI
import UIKit

struct EmbeddedTinodeView: UIViewControllerRepresentable {
    static let root = HostController()

    func makeUIViewController(context: Context) -> HostController { Self.root }
    func updateUIViewController(_ controller: HostController, context: Context) {}
}

final class HostController: UIViewController {
    private(set) var viewControllers: [UIViewController] = []

    func show(_ controller: UIViewController?) {
        for child in viewControllers {
            child.willMove(toParent: nil)
            child.view.removeFromSuperview()
            child.removeFromParent()
        }
        viewControllers = []
        guard let controller else { return }
        addChild(controller)
        controller.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(controller.view)
        NSLayoutConstraint.activate([
            controller.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            controller.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            controller.view.topAnchor.constraint(equalTo: view.topAnchor),
            controller.view.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        controller.didMove(toParent: self)
        viewControllers = [controller]
    }
}

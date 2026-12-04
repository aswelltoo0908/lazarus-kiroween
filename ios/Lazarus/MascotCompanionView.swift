import UIKit

/// Compact `34x42pt` 3-state mascot sprite for V6 Zone 1 (`header-mascot`),
/// plus a factory for the `42x50pt` in-flight `.pending` mascot inside bot cards.
final class MascotCompanionView: UIView {

    enum State {
        case idle
        case working
        case done
    }

    private let spriteView = UIImageView()
    private var stateToken = 0

    private static let idleImage: UIImage? = UIImage(named: "mascot_idle")
    private static let workingStaticImage: UIImage? = UIImage(named: "mascot_working")
    private static let thinkingFrames: [UIImage] = {
        return (0..<12).compactMap { UIImage(named: String(format: "mascot_thinking_%02d", $0)) }
    }()
    private static let doneFrames: [UIImage] = {
        return (0..<14).compactMap { UIImage(named: String(format: "mascot_done_%02d", $0)) }
    }()

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildUI()
        setState(.idle)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private func buildUI() {
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear
        isAccessibilityElement = false

        spriteView.translatesAutoresizingMaskIntoConstraints = false
        spriteView.contentMode = .scaleAspectFit
        spriteView.image = MascotCompanionView.idleImage
        addSubview(spriteView)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: 34),
            heightAnchor.constraint(equalToConstant: 42),
            spriteView.topAnchor.constraint(equalTo: topAnchor),
            spriteView.bottomAnchor.constraint(equalTo: bottomAnchor),
            spriteView.leadingAnchor.constraint(equalTo: leadingAnchor),
            spriteView.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
    }

    func setState(_ state: State) {
        stateToken += 1
        let currentToken = stateToken
        spriteView.layer.removeAllAnimations()

        switch state {
        case .idle:
            spriteView.stopAnimating()
            spriteView.animationImages = nil
            spriteView.image = MascotCompanionView.idleImage
            startGentleBreathing()

        case .working:
            if !MascotCompanionView.thinkingFrames.isEmpty {
                spriteView.image = MascotCompanionView.workingStaticImage ?? MascotCompanionView.idleImage
                spriteView.animationImages = MascotCompanionView.thinkingFrames
                spriteView.animationDuration = 0.78
                spriteView.animationRepeatCount = 0
                spriteView.startAnimating()
            } else {
                spriteView.image = MascotCompanionView.workingStaticImage ?? MascotCompanionView.idleImage
            }

        case .done:
            if !MascotCompanionView.doneFrames.isEmpty {
                spriteView.stopAnimating()
                spriteView.image = MascotCompanionView.idleImage
                spriteView.animationImages = MascotCompanionView.doneFrames
                spriteView.animationDuration = 0.88
                spriteView.animationRepeatCount = 1
                spriteView.startAnimating()
            } else {
                spriteView.image = MascotCompanionView.idleImage
            }

            DispatchQueue.main.asyncAfter(deadline: .now() + 0.90) { [weak self] in
                guard let self = self, self.stateToken == currentToken else { return }
                self.setState(.idle)
            }
        }
    }

    private func startGentleBreathing() {
        let anim = CABasicAnimation(keyPath: "transform.translation.y")
        anim.fromValue = 0.0
        anim.toValue = -1.6
        anim.duration = 1.7
        anim.autoreverses = true
        anim.repeatCount = .greatestFiniteMagnitude
        anim.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        spriteView.layer.add(anim, forKey: "mascotBreathe")
    }

    /// Creates the `42x50pt` animated thinking mascot shown inside an in-flight `.msg-bot .pending` card.
    static func makePendingThinkingView() -> UIImageView {
        let iv = UIImageView()
        iv.translatesAutoresizingMaskIntoConstraints = false
        iv.contentMode = .scaleAspectFit
        iv.image = workingStaticImage ?? idleImage
        if !thinkingFrames.isEmpty {
            iv.animationImages = thinkingFrames
            iv.animationDuration = 0.78
            iv.animationRepeatCount = 0
            iv.startAnimating()
        }
        NSLayoutConstraint.activate([
            iv.widthAnchor.constraint(equalToConstant: 42),
            iv.heightAnchor.constraint(equalToConstant: 50)
        ])
        return iv
    }
}

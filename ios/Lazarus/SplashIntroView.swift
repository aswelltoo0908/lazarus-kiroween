import UIKit

/// Full-screen launch & replayable splash overlay matching `/demo` (`.intro`).
/// Warm `#FAF7F0` canvas with `#FFE0AD` center halo, `118x140` `mascot_idle` spring-pop,
/// and bold `25pt` `"Lazarus"` wordmark, auto-exiting cleanly after `1.05s`.
final class SplashIntroView: UIView {

    private let glowView = UIView()
    private let mascotView = UIImageView()
    private let titleLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildUI()
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    private func buildUI() {
        backgroundColor = Palette.rgb(0xFAF7F0)
        isAccessibilityElement = false

        glowView.translatesAutoresizingMaskIntoConstraints = false
        glowView.backgroundColor = Palette.rgb(0xFFE0AD)
        glowView.layer.cornerRadius = 105
        glowView.alpha = 0.0
        glowView.transform = CGAffineTransform(scaleX: 0.72, y: 0.72)
        addSubview(glowView)

        mascotView.translatesAutoresizingMaskIntoConstraints = false
        mascotView.contentMode = .scaleAspectFit
        mascotView.image = UIImage(named: "mascot_idle")
        mascotView.alpha = 0.0
        mascotView.transform = CGAffineTransform(scaleX: 0.72, y: 0.72).translatedBy(x: 0, y: 12)
        addSubview(mascotView)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.text = "Lazarus"
        titleLabel.font = UIFont.systemFont(ofSize: 25, weight: .heavy)
        titleLabel.textColor = Palette.rgb(0x141417)
        titleLabel.textAlignment = .center
        titleLabel.alpha = 0.0
        addSubview(titleLabel)

        NSLayoutConstraint.activate([
            glowView.centerXAnchor.constraint(equalTo: centerXAnchor),
            glowView.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -16),
            glowView.widthAnchor.constraint(equalToConstant: 210),
            glowView.heightAnchor.constraint(equalToConstant: 210),

            mascotView.centerXAnchor.constraint(equalTo: centerXAnchor),
            mascotView.centerYAnchor.constraint(equalTo: centerYAnchor, constant: -18),
            mascotView.widthAnchor.constraint(equalToConstant: 118),
            mascotView.heightAnchor.constraint(equalToConstant: 140),

            titleLabel.topAnchor.constraint(equalTo: mascotView.bottomAnchor, constant: 6),
            titleLabel.centerXAnchor.constraint(equalTo: centerXAnchor)
        ])
    }

    static func play(over hostView: UIView) {
        for sub in hostView.subviews where sub is SplashIntroView {
            sub.removeFromSuperview()
        }
        let splash = SplashIntroView(frame: hostView.bounds)
        splash.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        hostView.addSubview(splash)

        UIView.animate(withDuration: 0.56,
                       delay: 0.02,
                       usingSpringWithDamping: 0.68,
                       initialSpringVelocity: 0.7,
                       options: [.curveEaseOut, .allowUserInteraction],
                       animations: {
            splash.glowView.alpha = 0.65
            splash.glowView.transform = CGAffineTransform(scaleX: 1.04, y: 1.04)
            splash.mascotView.alpha = 1.0
            splash.mascotView.transform = .identity
            splash.titleLabel.alpha = 1.0
        }, completion: nil)

        DispatchQueue.main.asyncAfter(deadline: .now() + 1.05) { [weak splash] in
            guard let splash = splash else { return }
            splash.isUserInteractionEnabled = false
            UIView.animate(withDuration: 0.24,
                           delay: 0,
                           options: [.curveEaseIn, .allowUserInteraction],
                           animations: {
                splash.alpha = 0.0
            }, completion: { _ in
                splash.removeFromSuperview()
            })
        }
    }
}

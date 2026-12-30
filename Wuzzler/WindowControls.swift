import SwiftUI

extension View {
    /// Our custom headers need the same clearance from iPad window controls
    /// that UIKit already provides for a standard navigation bar.
    @ViewBuilder
    func avoidingWindowControls() -> some View {
        if #available(iOS 26, *), UIDevice.current.userInterfaceIdiom == .pad {
            modifier(WindowControlInsets())
        } else {
            self
        }
    }
}

@available(iOS 26, *)
private struct WindowControlInsets: ViewModifier {
    @State private var insets = EdgeInsets()

    func body(content: Content) -> some View {
        content
            .padding(insets)
            .background {
                WindowInsetReader(insets: $insets)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

@available(iOS 26, *)
private struct WindowInsetReader: UIViewRepresentable {
    @Binding var insets: EdgeInsets

    final class Probe: UIView {
        var report: ((EdgeInsets) -> Void)?
        private var previous = EdgeInsets()

        override func layoutSubviews() {
            super.layoutSubviews()
            guard window != nil else { return }
            // SwiftUI already accounts for the ordinary safe area. Only add
            // the extra space required at corners of this particular header.
            let base = directionalEdgeInsets(for: .safeArea())
            let adapted = directionalEdgeInsets(for: .safeArea(cornerAdaptation: .horizontal))
            let extra = EdgeInsets(
                top: 0, leading: max(0, adapted.leading - base.leading),
                bottom: 0, trailing: max(0, adapted.trailing - base.trailing)
            )
            guard extra != previous else { return }
            previous = extra
            DispatchQueue.main.async { [weak self] in self?.report?(extra) }
        }

        override func safeAreaInsetsDidChange() {
            super.safeAreaInsetsDidChange()
            setNeedsLayout()
        }
    }

    func makeUIView(context: Context) -> Probe { Probe() }

    func updateUIView(_ view: Probe, context: Context) {
        view.report = { insets = $0 }
    }
}

import AppKit

/// A title, a value and a thick slider.
@MainActor
final class SliderRow: NSView {
    private let slider: PillSlider
    private let valueLabel = NSTextField(labelWithString: "")
    private let range: ClosedRange<Double>
    private let format: (Double) -> String

    init(title: String, symbol: String, range: ClosedRange<Double> = 0...1, value: Double, stops: Int = 0,
         format: @escaping (Double) -> String, onChange: @escaping (_ value: Double, _ isFinal: Bool) -> Void) {
        self.range = range
        self.format = format
        slider = PillSlider(symbol: symbol, stops: stops)
        super.init(frame: .zero)

        let titleLabel = NSTextField(labelWithString: title)
        titleLabel.font = .systemFont(ofSize: 12, weight: .medium)
        titleLabel.lineBreakMode = .byTruncatingTail
        titleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        valueLabel.textColor = .secondaryLabelColor
        slider.setAccessibilityLabel(title)
        slider.onChange = { [weak self] fraction, isFinal in
            guard let self else { return }
            let value = range.lowerBound + fraction * (range.upperBound - range.lowerBound)
            valueLabel.stringValue = format(value)
            slider.setAccessibilityValueDescription(format(value))
            onChange(value, isFinal)
        }
        show(value)

        for view in [titleLabel, valueLabel, slider] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            titleLabel.topAnchor.constraint(equalTo: topAnchor),
            valueLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            valueLabel.firstBaselineAnchor.constraint(equalTo: titleLabel.firstBaselineAnchor),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: valueLabel.leadingAnchor, constant: -8),
            slider.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 5),
            slider.leadingAnchor.constraint(equalTo: leadingAnchor),
            slider.trailingAnchor.constraint(equalTo: trailingAnchor),
            slider.heightAnchor.constraint(equalToConstant: 24),
            slider.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    func show(_ value: Double) {
        guard !slider.isDragging else { return }
        slider.fraction = (value - range.lowerBound) / (range.upperBound - range.lowerBound)
        valueLabel.stringValue = format(value)
        slider.setAccessibilityValueDescription(format(value))
    }
}

/// A slider like Control Center's, with its icon inside.
@MainActor
final class PillSlider: NSView {
    var onChange: (_ fraction: Double, _ isFinal: Bool) -> Void = { _, _ in }
    var fraction = 0.0 { didSet { needsDisplay = true } }
    private(set) var isDragging = false
    private let icon: NSImage?
    /// How many positions it snaps to, or 0 for any.
    private let stops: Int

    init(symbol: String, stops: Int) {
        self.stops = stops
        let style = NSImage.SymbolConfiguration(pointSize: 11, weight: .semibold)
            .applying(.init(paletteColors: [NSColor(white: 0.25, alpha: 1)]))
        icon = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?.withSymbolConfiguration(style)
        super.init(frame: .zero)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2, room = bounds.width - bounds.height
        let track = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        NSColor.labelColor.withAlphaComponent(0.14).setFill()
        track.fill()
        if stops > 1 {
            NSColor.labelColor.withAlphaComponent(0.35).setFill()
            for stop in 0..<stops {
                let x = radius + room * Double(stop) / Double(stops - 1)
                NSBezierPath(ovalIn: NSRect(x: x - 1.5, y: bounds.midY - 1.5, width: 3, height: 3)).fill()
            }
        }
        // Even at zero, the fill is a circle that holds the icon.
        let fill = NSRect(x: 0, y: 0, width: bounds.height + room * min(max(fraction, 0), 1), height: bounds.height)
        NSColor.white.withAlphaComponent(0.95).setFill()
        NSBezierPath(roundedRect: fill, xRadius: radius, yRadius: radius).fill()
        if let icon {
            // Wide icons shrink to stay inside the circle.
            let scale = min(1, 16 / max(icon.size.width, icon.size.height))
            let size = NSSize(width: icon.size.width * scale, height: icon.size.height * scale)
            icon.draw(in: NSRect(x: radius - size.width / 2, y: bounds.midY - size.height / 2,
                                 width: size.width, height: size.height))
        }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        isDragging = true
        move(event, isFinal: false)
    }

    override func mouseDragged(with event: NSEvent) { move(event, isFinal: false) }

    override func mouseUp(with event: NSEvent) {
        isDragging = false
        move(event, isFinal: true)
    }

    private func move(_ event: NSEvent, isFinal: Bool) {
        let x = convert(event.locationInWindow, from: nil).x
        set((x - bounds.height / 2) / (bounds.width - bounds.height), isFinal: isFinal)
    }

    private func set(_ value: Double, isFinal: Bool) {
        var value = min(max(value, 0), 1)
        if stops > 1 { value = (value * Double(stops - 1)).rounded() / Double(stops - 1) }
        guard value != fraction || isFinal else { return }
        fraction = value
        onChange(value, isFinal)
    }

    // MARK: VoiceOver

    override func isAccessibilityElement() -> Bool { true }
    override func accessibilityRole() -> NSAccessibility.Role? { .slider }
    override func accessibilityValue() -> Any? { fraction }
    override func accessibilityPerformIncrement() -> Bool { nudge(1) }
    override func accessibilityPerformDecrement() -> Bool { nudge(-1) }

    private func nudge(_ direction: Double) -> Bool {
        set(fraction + direction * (stops > 1 ? 1 / Double(stops - 1) : 0.05), isFinal: true)
        return true
    }
}

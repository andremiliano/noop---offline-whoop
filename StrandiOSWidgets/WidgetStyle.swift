import StrandDesign

/// Applies the app's chart look inside the extension. `StrandPalette.chartStyle` is a process global the
/// app sets from its own defaults, which the extension cannot read, so every widget and Live Activity drew
/// the default look whatever the app used. The app publishes the raw value in the snapshot; this sets it
/// at launch and again on every timeline, since the extension process can outlive a change.
enum WidgetStyle {
    static func apply(_ snap: WidgetSnapshot? = WidgetSnapshot.load()) {
        StrandPalette.chartStyle = ChartStyle.resolve(snap?.chartStyle ?? "")
    }
}

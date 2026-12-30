import SwiftUI
import StrandDesign

/// The workout NOOP just added, on a sheet of its own, raised by a tap on its notification. It sits above whatever
/// screen the app was on, so the tap never depends on where Today was.
struct WorkoutSuggestionSheet: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var repo: Repository

    var body: some View {
        NavigationStack {
            ScrollView {
                AutoWorkoutCard(alwaysShow: true)
                    .padding(NoopMetrics.space4)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(StrandPalette.surfaceBase.ignoresSafeArea())
            .navigationTitle(Text("New workout"))
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 320)
        #endif
    }
}

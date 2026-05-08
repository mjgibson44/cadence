import SwiftUI

struct SessionToggle: View {
    @Binding var selectedMode: SessionMode

    var body: some View {
        Picker("Mode", selection: $selectedMode) {
            ForEach(SessionMode.allCases, id: \.self) { mode in
                Text(mode.label).tag(mode)
            }
        }
        .pickerStyle(.segmented)
        .labelsHidden()
    }
}

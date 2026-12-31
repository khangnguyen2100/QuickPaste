import SwiftUI

struct AppearanceSettingsTab: View {
    @AppStorage(AppTheme.defaultsKey) private var theme: AppTheme = .system

    var body: some View {
        Form {
            Picker("Theme", selection: $theme) {
                ForEach(AppTheme.allCases) { theme in
                    Text(theme.rawValue).tag(theme)
                }
            }
            .pickerStyle(.menu)
            .onChange(of: theme) { theme.apply() }
        }
        .formStyle(.grouped)
        .padding()
    }
}

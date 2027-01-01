import SwiftUI

@main
struct OrreryApp: App {
    var body: some Scene {
        WindowGroup { Home() }
    }

    init() { Reminders.shared.begin() }
}

struct Home: View {
    @ObservedObject private var page = OrreryPage.shared

    var body: some View {
        ZStack {
            Color(uiColor: .systemBackground)
            PageView()
            if let trouble = page.trouble {
                VStack(spacing: 16) {
                    Text("Can't reach Orrery").font(.headline)
                    Text(trouble).font(.footnote).foregroundColor(.secondary).multilineTextAlignment(.center)
                    Button("Try again") { page.open() }.buttonStyle(.borderedProminent)
                }
                .padding(32)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color(uiColor: .systemBackground))
            }
        }
        .ignoresSafeArea()
    }
}

struct PageView: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView { OrreryPage.shared.web }
    func updateUIView(_ view: UIView, context: Context) {}
}

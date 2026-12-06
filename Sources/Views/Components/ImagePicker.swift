import SwiftUI
import UniformTypeIdentifiers

struct ImageImporter: View {
    @Binding var selectedURL: URL?
    @State private var isPresented = false

    var body: some View {
        Button {
            isPresented = true
        } label: {
            EmptyView()
        }
        .fileImporter(
            isPresented: $isPresented,
            allowedContentTypes: [.png, .jpeg],
            allowsMultipleSelection: false
        ) { result in
            switch result {
            case .success(let urls):
                selectedURL = urls.first
            case .failure:
                selectedURL = nil
            }
        }
    }
}

struct FilePickerButton: View {
    let title: String
    let icon: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .font(.system(size: 20))
                    .frame(width: 24)

                Text(title)
                    .font(.body)

                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .background(Color(nsColor: .controlBackgroundColor))
            .clipShape(RoundedRectangle(cornerRadius: 10))
        }
        .buttonStyle(.plain)
    }
}
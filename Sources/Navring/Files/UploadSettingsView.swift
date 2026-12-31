import SwiftUI

struct UploadSettingsView: View {
    @ObservedObject var settings = UploadSettings.shared

    var body: some View {
        Form {
            Section {
                Picker("Upload to", selection: $settings.host) {
                    ForEach(UploadHost.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(summary)
            }
            switch settings.host {
            case .none: EmptyView()
            case .hackClub:
                Section {
                    KeyField(title: "API key", prompt: "sk_cdn_…", host: .hackClub, keys: settings.keys)
                    Link("Get a key from Hack Club CDN", destination: URL(string: "https://cdn.hackclub.com/api_keys")!)
                }
            case .litterbox:
                Section {
                    Picker("Delete after", selection: $settings.lifetime) {
                        Text("1 hour").tag("1h")
                        Text("12 hours").tag("12h")
                        Text("1 day").tag("24h")
                        Text("3 days").tag("72h")
                    }
                    .pickerStyle(.segmented)
                }
            case .custom:
                Section {
                    TextField("Address", text: $settings.address, prompt: Text("https://example.com/api/upload"))
                    if !settings.address.isEmpty, settings.customAddress == nil {
                        Text("Use a complete https address.").font(.caption).foregroundStyle(.orange)
                    }
                    TextField("File field", text: $settings.fileField, prompt: Text("file"))
                    TextField("Link in the answer", text: $settings.linkPath, prompt: Text("The whole answer"))
                    TextField("Key header", text: $settings.header, prompt: Text("Authorization"))
                    KeyField(title: "Key", prompt: "Bearer …", host: .custom, keys: settings.keys)
                } footer: {
                    Text("Works with any host that takes a form upload. For a link inside JSON, write its place, such as url or files.0.url. Leave the key empty if the host needs none.")
                }
            }
            if settings.host != .none {
                Section {
                    Toggle("Ask before uploading", isOn: $settings.asksFirst)
                } footer: {
                    Text("Drop files on Upload in the ring and the link is copied for you. Anyone with the link can open the file. Hidden details, such as where a photo was taken, stay in it.")
                }
            }
        }
        .formStyle(.grouped)
        .animation(.smooth(duration: 0.25), value: settings.host)
    }

    private var summary: String {
        switch settings.host {
        case .none: "Uploads are off. Choose where your files should go to turn them on."
        case .hackClub: "Free permanent links for Hack Clubbers. You can delete files on its website."
        case .litterbox: "Temporary links. No account needed, and files are deleted by themselves."
        case .custom: "Your own host, or any other with an upload API."
        }
    }
}

/// The key is only written when it is saved, and saving an empty one removes it.
private struct KeyField: View {
    let title: String
    let prompt: String
    let host: UploadHost
    let keys: UploadKeys
    @State private var key = ""

    var body: some View {
        HStack {
            SecureField(title, text: $key, prompt: Text(prompt))
            DoneButton("Save", done: "Saved") { try keys.save(key, host) }
        }
        .onAppear { key = keys.read(host) }
    }
}

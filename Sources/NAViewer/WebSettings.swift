import NAWeb
import SwiftUI

struct WebSettings: View {
    let server: WebServer
    @AppStorage(WebServer.setting) private var isOn = false
    @AppStorage(WebServer.portSetting) private var port = WebServer.usualPort
    @AppStorage(WebServer.networkSetting) private var fromNetwork = false

    var body: some View {
        Form {
            Section {
                Toggle("Let paired devices use NA Viewer", isOn: $isOn)
                if isOn {
                    Picker("Accept connections from", selection: $fromNetwork) {
                        Text("This Mac only").tag(false)
                        Text("Any device that can reach it").tag(true)
                    }
                    LabeledContent("Port") {
                        TextField("Port", value: $port, format: .number.grouping(.never)).labelsHidden().multilineTextAlignment(.trailing).frame(width: 70)
                    }
                    switch server.status {
                    case .on(let port):
                        LabeledContent("Address on this Mac") {
                            if let url = URL(string: "http://localhost:\(String(port))") { Link(url.absoluteString, destination: url) }
                        }
                    case .failed(let problem): Label(problem, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    case .starting, .off: Text("Starting…").foregroundStyle(.secondary)
                    }
                }
            } footer: {
                note("A web app for your phone, to see, add and change what is in your todo files. NA Viewer has to be running and the Mac awake; it keeps running when you close its window. "
                     + (fromNetwork ? "Connections aren’t encrypted by NA Viewer, so use a private network or tunnel that encrypts them." : "To reach it from a phone, use a tunnel or proxy on this Mac that encrypts the connection."))
            }
            if isOn {
                Section("Devices") {
                    ForEach(server.devices) { device in
                        HStack {
                            VStack(alignment: .leading) {
                                Text(device.name)
                                Text((device.onlyAdds ? "Can only add actions. " : "") + (device.seen.map { "Last used \($0.formatted(.relative(presentation: .named)))" } ?? "Not used yet")).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Button("Remove") { server.remove(device) }.help("Stop this device from using NA Viewer")
                        }
                    }
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        if let code = server.pairing, !code.isOver(context.date) {
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(code.spaced).font(.system(.title, design: .monospaced).weight(.semibold)).textSelection(.enabled)
                                    Text("Type this on the device within \(Text(timerInterval: context.date...code.expires)).").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Cancel") { server.stopPairing() }
                            }
                        } else {
                            Button("Pair a Device…") { server.startPairing() }
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: [isOn ? 1 : 0, port, fromNetwork ? 1 : 0]) { server.restart() }
    }

    private func note(_ text: String) -> some View {
        Text(text).foregroundStyle(.secondary).multilineTextAlignment(.leading).frame(maxWidth: .infinity, alignment: .leading)
    }
}

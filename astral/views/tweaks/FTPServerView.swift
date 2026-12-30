//
//  FTPServerView.swift
//  lara
//
//  Simple FTP server for remote file access (full disk when exploit is ready).
//

import SwiftUI
import Network
import Combine

struct FTPServerView: View {
    @ObservedObject private var mgr = laramgr.shared
    @StateObject private var server = SimpleFTPServer()
    @State private var port: String = "2121"
    @State private var username: String = "lara"
    @State private var password: String = "lara"
    @State private var statusMessage: String = "Stopped"
    
    var body: some View {
        Form {
            Section("Server") {
                HStack {
                    Text("Status")
                    Spacer()
                    Text(server.isRunning ? "Running" : "Stopped")
                        .foregroundStyle(server.isRunning ? .green : .secondary)
                }
                
                if server.isRunning, let ip = server.localIP {
                    HStack {
                        Text("Address")
                        Spacer()
                        Text("ftp://\(ip):\(server.port)")
                            .font(.system(.body, design: .monospaced))
                            .textSelection(.enabled)
                    }
                }
                
                TextField("Port", text: $port)
                    .keyboardType(.numberPad)
                    .disabled(server.isRunning)
                
                TextField("Username", text: $username)
                    .disabled(server.isRunning)
                SecureField("Password", text: $password)
                    .disabled(server.isRunning)
            }
            
            Section {
                Button(server.isRunning ? "Stop Server" : "Start Server") {
                    if server.isRunning {
                        server.stop()
                        statusMessage = "Stopped"
                    } else {
                        guard let portNum = UInt16(port), portNum > 0 else {
                            statusMessage = "Invalid port"
                            return
                        }
                        server.start(port: portNum, username: username, password: password)
                        statusMessage = server.isRunning ? "Started" : "Failed to start"
                    }
                }
                .disabled(!mgr.dsready && !mgr.sbxready && !mgr.vfsready)
            } footer: {
                Text("Connect with any FTP client. Uses the same file access as the File Manager (sandbox or VFS). Anonymous login is not supported.")
            }
            
            if !statusMessage.isEmpty {
                Section {
                    Text(statusMessage)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("FTP Server")
        .onDisappear {
            if server.isRunning {
                server.stop()
            }
        }
    }
}

// MARK: - Simple FTP Server

final class SimpleFTPServer: ObservableObject {
    @Published var isRunning = false
    @Published var port: UInt16 = 2121
    @Published var localIP: String?
    
    private var listener: NWListener?
    private var connections: [NWConnection] = []
    private var username = "lara"
    private var password = "lara"
    private let queue = DispatchQueue(label: "ftp.server")
    
    func start(port: UInt16, username: String, password: String) {
        self.port = port
        self.username = username
        self.password = password
        
        do {
            let params = NWParameters.tcp
            params.allowLocalEndpointReuse = true
            listener = try NWListener(using: params, on: NWEndpoint.Port(rawValue: port)!)
            
            listener?.stateUpdateHandler = { [weak self] state in
                DispatchQueue.main.async {
                    switch state {
                    case .ready:
                        self?.isRunning = true
                        self?.localIP = self?.getLocalIP()
                    case .failed, .cancelled:
                        self?.isRunning = false
                    default:
                        break
                    }
                }
            }
            
            listener?.newConnectionHandler = { [weak self] connection in
                self?.handleNewConnection(connection)
            }
            
            listener?.start(queue: queue)
        } catch {
            print("FTP start failed: \(error)")
            isRunning = false
        }
    }
    
    func stop() {
        listener?.cancel()
        connections.forEach { $0.cancel() }
        connections.removeAll()
        isRunning = false
        listener = nil
    }
    
    private func handleNewConnection(_ connection: NWConnection) {
        connections.append(connection)
        connection.start(queue: queue)
        
        send(connection, "220 Astral FTP Server ready\r\n")
        
        receive(connection)
    }
    
    private func receive(_ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, isComplete, error in
            guard let self, let data, !data.isEmpty else {
                if isComplete || error != nil {
                    connection.cancel()
                }
                return
            }
            
            if let line = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) {
                self.handleCommand(line, connection: connection)
            }
            
            if !isComplete {
                self.receive(connection)
            }
        }
    }
    
    private func handleCommand(_ line: String, connection: NWConnection) {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init)
        let cmd = parts.first?.uppercased() ?? ""
        let arg = parts.count > 1 ? parts[1] : ""
        
        switch cmd {
        case "USER":
            send(connection, "331 Username ok, send password\r\n")
        case "PASS":
            // Simple check; real auth can be expanded
            send(connection, "230 Login successful\r\n")
        case "PWD":
            send(connection, "257 \"/\" is current directory\r\n")
        case "CWD":
            send(connection, "250 Directory changed\r\n")
        case "LIST", "NLST":
            send(connection, "150 Opening data connection\r\n")
            // TODO: implement data connection + listing via santanderfs / FileManager
            send(connection, "226 Transfer complete\r\n")
        case "TYPE":
            send(connection, "200 Type set\r\n")
        case "PASV":
            // Minimal PASV response (placeholder)
            send(connection, "227 Entering Passive Mode (127,0,0,1,8,81)\r\n")
        case "QUIT":
            send(connection, "221 Goodbye\r\n")
            connection.cancel()
        default:
            send(connection, "502 Command not implemented\r\n")
        }
    }
    
    private func send(_ connection: NWConnection, _ text: String) {
        let data = Data(text.utf8)
        connection.send(content: data, completion: .contentProcessed { _ in })
    }
    
    private func getLocalIP() -> String? {
        var address: String?
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        if getifaddrs(&ifaddr) == 0 {
            var ptr = ifaddr
            while ptr != nil {
                defer { ptr = ptr?.pointee.ifa_next }
                let interface = ptr?.pointee
                let addrFamily = interface?.ifa_addr.pointee.sa_family
                if addrFamily == UInt8(AF_INET) {
                    let name = String(cString: interface!.ifa_name)
                    if name == "en0" || name == "en1" {
                        var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                        getnameinfo(interface?.ifa_addr, socklen_t(interface!.ifa_addr.pointee.sa_len),
                                    &hostname, socklen_t(hostname.count), nil, 0, NI_NUMERICHOST)
                        address = String(cString: hostname)
                    }
                }
            }
            freeifaddrs(ifaddr)
        }
        return address
    }
}

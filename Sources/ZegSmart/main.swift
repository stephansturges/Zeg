import Darwin
import Foundation
import ZegCore

func send(_ response: EditorReply) {
    do {
        var line = try JSONEncoder().encode(response)
        line.append(10)
        try FileHandle.standardOutput.write(contentsOf: line)
    } catch { exit(1) }
}

var limit = rlimit(rlim_cur: 0, rlim_max: 0)
_ = setrlimit(RLIMIT_CORE, &limit)
signal(SIGPIPE, SIG_IGN)
guard CommandLine.arguments.count == 3,
      let runtime = try? SharedEditorRuntime(
        modelURL: URL(fileURLWithPath: CommandLine.arguments[1]),
        adapter: URL(fileURLWithPath: CommandLine.arguments[2])
      ) else { exit(2) }

send(.ready(runtime.backend.rawValue, runtime.smartReady))
while let line = readLine() {
    autoreleasepool {
        guard let request = try? JSONDecoder().decode(EditorRequest.self, from: Data(line.utf8)) else { exit(3) }
        switch request {
        case let .quick(text, format, style, deadline):
            send(runtime.quick(text, format: format, style: style, deadline: deadline))
        case let .smart(text):
            let result = runtime.smart(text) { bytes, count in
                if let bytes, count > 0 { send(.piece(Data(bytes: bytes, count: count))) }
            }
            send(.done(result))
            if result == 5 { exit(5) }
        }
    }
}
runtime.unload()

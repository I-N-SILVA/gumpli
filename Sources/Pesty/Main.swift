import AppKit

@main
struct GumpliMain {
    static func main() {
        let app = NSApplication.shared
        if let index=CommandLine.arguments.firstIndex(of:"--render-icons"),CommandLine.arguments.count>index+1 {
            do {try IconRenderer.render(into:URL(fileURLWithPath:CommandLine.arguments[index+1]))}
            catch {fputs(error.localizedDescription+"\n",stderr);exit(1)}
            return
        }
        if CommandLine.arguments.contains("--checks") {MacIntegrationChecks.run();return}
        let delegate = AppController.shared
        app.delegate = delegate
        app.run()
    }
}

import AppKit
import Darwin

@main
struct GumpliMain {
    static func main() {
        if let index=CommandLine.arguments.firstIndex(of:"--after-preview-exit") {
            guard CommandLine.arguments.count > index+1,
                  let parent=Int32(CommandLine.arguments[index+1]) else {return}
            // Register the new AppKit instance only after the preview has fully
            // exited. Overlapping instances of this accessory app can lose the
            // new window's activation and collide over the global shortcut.
            guard PreviewHandoff.waitForExit(of:parent) else {return}
        }
        let app = NSApplication.shared
        if let index=CommandLine.arguments.firstIndex(of:"--render-welcome"),CommandLine.arguments.count>index+1 {
            do {try IconRenderer.renderWelcome(to:URL(fileURLWithPath:CommandLine.arguments[index+1]))}
            catch {fputs(error.localizedDescription+"\n",stderr);exit(1)}
            return
        }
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

import AppKit

let usage = """
    Usage:
      Mirage                      run the app
      Mirage --selftest           create a temporary virtual display for a few seconds,
                                  check modes, live changes and Keep Awake, then remove it
      Mirage --selftest-arrangement
                                  mirroring and main display with two temporary displays;
                                  briefly moves the main display, then restores it
      Mirage --render-ui <dir>    render the window to PNGs (light and dark) in <dir>
      Mirage --render-docs <dir>  render clean screens for the website and videos
      Mirage --version            print the version
      Mirage --help               show this help
    """

let arguments = Array(CommandLine.arguments.dropFirst())
// Launch Services can pass single-dash arguments (-psn_…, -NSDocument…); only
// double-dash ones are Mirage's.
let flags = arguments.filter { $0.hasPrefix("--") }

@MainActor var appDelegate: AppDelegate?

switch flags.first {
case "--selftest":
    MainActor.assumeIsolated { SelfTest.run() }
case "--selftest-arrangement":
    MainActor.assumeIsolated { SelfTest.run(arrangement: true) }
case "--render-ui":
    guard let index = arguments.firstIndex(of: "--render-ui"), index + 1 < arguments.count else {
        print(usage)
        exit(2)
    }
    let directory = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
    MainActor.assumeIsolated { Snapshots.run(directory: directory) }
case "--render-docs":
    guard let index = arguments.firstIndex(of: "--render-docs"), index + 1 < arguments.count else {
        print(usage)
        exit(2)
    }
    let directory = URL(fileURLWithPath: arguments[index + 1], isDirectory: true)
    MainActor.assumeIsolated { DocsRenders.run(directory: directory) }
case "--help":
    print(usage)
case "--version":
    let info = Bundle.main.infoDictionary
    print("Mirage \(info?["CFBundleShortVersionString"] as? String ?? "dev") (\(info?["CFBundleVersion"] as? String ?? "0"))")
case let flag?:
    print("Unknown option \(flag)\n")
    print(usage)
    exit(2)
case nil:
    MainActor.assumeIsolated {
        let delegate = AppDelegate()
        appDelegate = delegate
        NSApplication.shared.delegate = delegate
        NSApplication.shared.run()
    }
}

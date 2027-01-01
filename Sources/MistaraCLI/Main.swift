// The command line as its own program (`mistara` on Linux, and on a Mac without the window).
import Foundation
import MistaraCore
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

@main enum MistaraCLI {
    static func main() async {
        setvbuf(stdout, nil, _IOLBF, 0)
        let args = Array(CommandLine.arguments.dropFirst())
        guard let c = args.first else { print(Command.help); exit(2) }
        guard let run = Command.all[c] else { print("Mistara does not know \"\(c)\".\n\(Command.help)"); exit(2) }
        exit(await run(Array(args.dropFirst())))
    }
}

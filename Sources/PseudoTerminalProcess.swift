// M6 remote terminal: one child process on its own pseudo-terminal (docs/m6-remote-terminal.md).
// The only file allowed to call forkpty (guarded by verify-macos.sh). SwiftTerm 1.11's LocalProcess is not used: when the
// pseudo-terminal closes before the exit notice arrives, it neither reports the exit nor reaps the child.
import Foundation

@MainActor
final class PseudoTerminalProcess {
    /// Called on the main thread with every piece of output.
    var onOutput: (ArraySlice<UInt8>) -> Void = { _ in }
    /// Called once, after the last output. nil = ended by a signal.
    var onExit: (Int?) -> Void = { _ in }

    /// waitpid without waiting; tests replace it.
    var reap: (pid_t, UnsafeMutablePointer<Int32>) -> pid_t = { waitpid($0, $1, WNOHANG) }

    private(set) var pid: pid_t = 0
    private var master: Int32 = -1
    private var reader: DispatchSourceRead?
    private var exitMonitor: DispatchSourceProcess?
    private var pendingInput = Data()
    private var isWriteScheduled = false
    private var waitStatus: Int32?
    private var hasFinished = false

    /// Input the program does not read is kept up to this size, then dropped.
    private static let maximumPendingInput = 1024 * 1024
    private static let readSize = 64 * 1024

    func start(
        executable: String, arguments: [String], environment: [String], directory: String, cols: Int, rows: Int
    ) -> Bool {
        // Everything the child needs is prepared before the fork: in a multithreaded app the child may only make
        // system calls until it has exec'ed (allocating there can deadlock).
        var argv = arguments.map { strdup($0) } + [nil]
        var envp = environment.map { strdup($0) } + [nil]
        let path = strdup(executable)
        let home = strdup(directory)
        defer {
            argv.forEach { free($0) }
            envp.forEach { free($0) }
            free(path)
            free(home)
        }
        var window = winsize(ws_row: UInt16(rows), ws_col: UInt16(cols), ws_xpixel: 0, ws_ypixel: 0)
        let descriptorLimit = min(getdtablesize(), 4096)
        var descriptor: Int32 = -1
        let child = argv.withUnsafeMutableBufferPointer { argv in
            envp.withUnsafeMutableBufferPointer { envp -> pid_t in
                let child = forkpty(&descriptor, nil, nil, &window)
                if child == 0 {
                    // The app's sockets and files are none of the shell's business.
                    var open: Int32 = 3
                    while open < descriptorLimit {
                        Darwin.close(open)
                        open += 1
                    }
                    signal(SIGPIPE, SIG_DFL)
                    chdir(home)
                    execve(path, argv.baseAddress, envp.baseAddress)
                    _exit(127)
                }
                return child
            }
        }
        guard child > 0 else { return false }
        pid = child
        master = descriptor
        _ = fcntl(descriptor, F_SETFD, FD_CLOEXEC)
        _ = fcntl(descriptor, F_SETFL, O_NONBLOCK)

        // The handlers keep this object alive until the process has ended; finish() breaks the cycle.
        let reader = DispatchSource.makeReadSource(fileDescriptor: descriptor, queue: .main)
        reader.setEventHandler { MainActor.assumeIsolated { self.readAvailable() } }
        reader.setCancelHandler { Darwin.close(descriptor) }
        self.reader = reader
        reader.resume()

        let monitor = DispatchSource.makeProcessSource(identifier: child, eventMask: .exit, queue: .main)
        monitor.setEventHandler { MainActor.assumeIsolated { self.exitWasReported() } }
        exitMonitor = monitor
        monitor.resume()
        return true
    }

    func write(_ data: Data) {
        guard master >= 0, pendingInput.count + data.count <= Self.maximumPendingInput else { return }
        pendingInput.append(data)
        flushInput()
    }

    func resize(cols: Int, rows: Int) {
        guard master >= 0 else { return }
        var window = winsize(ws_row: UInt16(rows), ws_col: UInt16(cols), ws_xpixel: 0, ws_ypixel: 0)
        _ = ioctl(master, TIOCSWINSZ, &window)
    }

    /// Ends it the way closing a terminal window does: hang up, then force after two seconds.
    func hangUp() {
        signalAll(SIGHUP)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            MainActor.assumeIsolated { self.signalAll(SIGKILL) }
        }
    }

    /// The pid stays reserved until it is reaped, so it cannot refer to anything else while waitStatus is nil.
    private func signalAll(_ number: Int32) {
        guard pid > 0, waitStatus == nil else { return }
        if master >= 0 {
            let foreground = tcgetpgrp(master)
            if foreground > 0, foreground != pid { kill(-foreground, number) }
        }
        kill(-pid, number)
    }

    private func flushInput() {
        while master >= 0, !pendingInput.isEmpty {
            let written = pendingInput.withUnsafeBytes { Darwin.write(master, $0.baseAddress, $0.count) }
            if written > 0 {
                pendingInput = Data(pendingInput.dropFirst(written))
            } else if written < 0, errno == EINTR {
                continue
            } else if written < 0, errno == EAGAIN {
                guard !isWriteScheduled else { return }
                isWriteScheduled = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) {
                    MainActor.assumeIsolated {
                        self.isWriteScheduled = false
                        self.flushInput()
                    }
                }
                return
            } else {
                pendingInput.removeAll()
            }
        }
    }

    private func readAvailable() {
        guard master >= 0 else { return }
        var bytes = [UInt8](repeating: 0, count: Self.readSize)
        let count = read(master, &bytes, bytes.count)
        if count > 0 {
            onOutput(bytes[0..<count])
        } else if count < 0, errno == EAGAIN || errno == EINTR {
            return
        } else {
            closeMaster()
            reapIfEnded()
        }
    }

    private func closeMaster() {
        master = -1
        pendingInput.removeAll()
        reader?.cancel()
        reader = nil
    }

    /// The notice comes only once, and may come a few milliseconds before the process can be reaped.
    private func exitWasReported() {
        reapIfEnded()
        guard waitStatus == nil else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.01) { MainActor.assumeIsolated { self.exitWasReported() } }
    }

    private func reapIfEnded() {
        if waitStatus == nil {
            var status: Int32 = 0
            guard reap(pid, &status) == pid else { return }
            waitStatus = status
        }
        if master < 0 {
            finish()
        } else {
            // Output may still be on its way — or a background child keeps the terminal open, so do not wait for long.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { MainActor.assumeIsolated { self.finish() } }
        }
    }

    private func finish() {
        guard !hasFinished, let waitStatus else { return }
        hasFinished = true
        closeMaster()
        exitMonitor?.cancel()
        exitMonitor = nil
        onExit(waitStatus & 0x7f == 0 ? Int((waitStatus >> 8) & 0xff) : nil)
        onOutput = { _ in }
        onExit = { _ in }
    }
}

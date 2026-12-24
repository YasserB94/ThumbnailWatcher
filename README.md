# ThumbnailWatch

> [!WARNING]
> When the combined process count exceeds the limit, ThumbnailWatch sends SIGKILL to all matching processes.

A Swift package for macOS that: 
- watches `WebThumbnailExtension` and `OfficeThumbnailExtension`
- terminates them when too many accumulate
- reports which files they had open.

## Why it exists

Debugging a client's device we noticed heavy cpu consumption from WebThumbnailExtension.
The machine was upgraded and freshly re-installed yet the issue occurs on the newer machine with vastly more resources as well.

Notable, is that this only occurs when working with Microsoft Office Applications (Word/Excel) 

The client would have to navigate into Activity Monitor on a frozen device and attempt to force quit all the processes or reboot their device

It seems related to a bug relating QuickLook thumbnail generation and certain Office files.
Researching this issue, unfortunately resulted in the conclusion that Microsoft blames Apple, and Apple does not see this as a priority.
_(I have found 3y+ old reports of this issue.)_

The goal is simple; Automate killing the processes when they are building up and identify problematic files.
_(According to some posts; re-saving problematic excel files under a different format, eg xlsx to xls or vice-versa could resolve the issue)_

Since the libproc api is new to me I decided to keep this core logic in a separate repo.
This also allows me to easily build small applications or cli tools sharing this logic.


## How it works

- The watcher scans immediately, then waits 5 seconds between scans by default. 
- It counts both proces names towards the threshold. CPU usage doesn't affect the decision.

> **With the default limit of 9, a count of 10 triggers SIGKILL for all 10 matching processes.** This can interrupt thumbnail generation. _(Since OfficeThumbnailExtension seems to be the cause of the repeated calls its killed as well.)_

Each scan that exceeds the threshold is a separate incident. Both callbacks receive the same `incidentID` (a UUID) as their first argument, so you can group records from that scan.

- `onBeforeTerminationCallback` (optional) receives each process and its open file paths before the watcher attempts to terminate it.
- `onTerminated` receives the full batch once processing finishes.

> [!NOTE] 
> The code silently skips processes on permission errors. 
> run as the same user that triggers the Thumbnail processes or root


## Getting started

Requires macOS 13 or later.
Add this repository as a local Swift package and link the `ThumbnailWatch` library to your target.

```swift
import ThumbnailWatch

let watcher = try ThumbnailWatcher(
    onTerminated: { incidentID, processes in
        // WARN: This example prints full paths, 
        // which can include usernames and document names.
        for process in processes {
            print(incidentID, process.info.name, process.info.pid, process.filePaths)
        }
    },
    onBeforeTerminationCallback: { incidentID, process, _ in
        print(incidentID, "Attempting to terminate PID", process.pid)
    },
    terminationThreshold: 5, // kills when 6 or more are running 
    interval: .seconds(5) // check every 5s
)

try await watcher.start()

```

`start()` waits until monitoring ends. 
Call `await watcher.stop()` from another task to request cancellation. 

### Configuration

Set these options when creating the watcher or update them from another task while it runs.

| Option | Default | Allowed range | When changes take effect |
| --- | --- | --- | --- |
| `terminationThreshold` | 9 | 5–20 processes | On the next scan |
| `interval` | 5 seconds | 1–60 seconds | After the current wait finishes |

```swift
try await watcher.setTerminationThreshold(15) // Terminate all matches at 16 or more.
try await watcher.setInterval(.seconds(10))
```

The initializer and setters throw `ThumbnailWatcherError` for out-of-range values. A rejected update leaves that setting unchanged.

### Error handling

If a callback throws, monitoring stops and `start()` propagates the error.

```swift
import Foundation

do {
    try await watcher.start()
} catch is CancellationError {
    // Expected when stop() interrupts the wait between scans.
} catch ThumbnailWatcherError.alreadyStarted {
    // The existing monitoring task keeps running.
    print("The watcher is already running.")
} catch ThumbnailWatcherError.terminationFailed(let errorCode, let pid) {
    // SIGKILL failed with an unrecognized errno value.
    print("Failed to send SIGKILL to PID \(pid) (errno \(errorCode)).")
} catch let error as POSIXError {
    print("System call failed:", error.code, error.localizedDescription)
} catch let error as ProcessInspectorError {
    print("Process inspection failed:", error)
} catch {
    print("Monitoring stopped with error:", error)
}
```

## Privacy

ThumbnailWatch keeps the latest process snapshot in memory. It doesn't save or transmit the data.
Callbacks can receive full file paths that reveal usernames and document names. Redact sensitive details before logging or sharing them.

## License

[MIT](LICENSE.md)


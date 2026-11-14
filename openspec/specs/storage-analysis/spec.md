## Requirements

### Requirement: Storage Analysis in Settings
Storage analysis SHALL be a dedicated Settings sidebar category, available in both distributions on macOS 15+ and arm64. Panel, app menu, Tools and the existing launch argument SHALL route to the same Settings page and shared in-memory analysis session. No separate analysis window or sunburst visualization SHALL be created. Opening the page SHALL NOT start a scan or report a synthetic zero-byte disk total. It SHALL use the existing native Settings shell, semantic surfaces, standard buttons and a native table, with no additional colored cards or glass layers.

### Requirement: Explicit Scope and Authorization
The user SHALL select a folder through NSOpenPanel before an initial scan in either distribution. App Store builds SHALL retain App Sandbox, documented user-selected read/write access and balanced security-scoped URL access. No privileged helper, private API, shell scan, elevated permission request or automatic whole-system scan SHALL be introduced. Protected locations MAY remain unreadable; permissions SHALL NOT be bypassed or represented as successful scans. Scope grants SHALL be kept in memory for the current session and replaced/released appropriately.

### Requirement: Conventional File Browser
The page SHALL show selected-scope logical bytes, inspected-entry count, optional volume available capacity and explicit scan state. Before a result exists it SHALL show a neutral waiting/empty state rather than 0 KB. A native table SHALL show names, file sizes and shares of the current directory (or selected root for large-file mode). It SHALL support parent/breadcrumb navigation, a search of the indexed list, multi-selection and descending size order. The largest-file view SHALL list at most 300 ordinary files/packages, excluding duplicate entries within packages. A user action MAY reveal a selected item in Finder. Large directory indexes SHALL explicitly aggregate omitted entries as non-deletable “other files”; the user MAY reveal their parent in Finder.

### Requirement: Bounded Metadata Enumeration
Scanning SHALL use Foundation DirectoryEnumerator to enumerate a directory lazily instead of materializing its children array. A serial background executor SHALL prevent repeated requests from creating concurrent scan workers. Work SHALL check cancellation between entries, use a monotonic deadline and stop at 2,000,000 inspected entries, 100,000 indexed directories/links, or 180 seconds of cooperative work. Operating-system metadata calls can still block until the OS returns; these are not hard filesystem I/O timeouts.

Symbolic links SHALL not be traversed, physical containment SHALL be checked before descending, and nested mounts/virtual root aliases SHALL be skipped. Breadth-first traversal SHALL aggregate descendants once with personal-directory priority. No file contents SHALL be read or cloud placeholders deliberately downloaded. Logical sizes SHALL NOT be labelled as physical disk usage or guaranteed reclaimable capacity.

The scanner SHALL retain at most 75,000 visible ordinary files, at most 256 per directory, plus the global largest 300. Directory and largest-file indexes SHALL be prepared in the worker. All inspected file sizes SHALL contribute to totals even when omitted from the visible index. Progress SHALL be throttled to about twice per second, including inside a large flat directory, with partial previews about every eight seconds. Errors SHALL mark affected ancestors incomplete while retaining up to 100 unreadable paths. An unreadable initial directory SHALL not be treated as an empty readable folder.

### Requirement: Scan Lifecycle
Leaving the storage page or closing Settings SHALL cancel active scanning and invalidate pending updates; stale work SHALL not overwrite a newer request. A new scan SHALL clear the old cleanup selection. Completed/partial results SHALL remain identifiable as such and reusable within the same session. Choosing a scope SHALL use a native asynchronous sheet when a host window exists.

### Requirement: Reviewed Recoverable Cleanup
Selected complete entries MAY be collected for cleanup. The compact collector SHALL show count and logical size, permit removal and deduplicate parents/descendants. A review sheet SHALL list the frozen items, names, paths, sizes and count before confirmation. Only the exact reviewed collector may be acted upon. The chosen root, standard top-level/home directories, the running app, links and incomplete folders SHALL remain protected.

Trash operations SHALL use public NSFileCoordinator with forDeleting coordination and FileManager.trashItem, with no permanent-deletion fallback or automatic empty-Trash action. Before each move, physical containment, links, identity and modification date SHALL be rechecked. Complete directories/packages SHALL additionally undergo a bounded metadata rescan and compare all descendant metadata signatures and logical size; unchanged top-directory timestamps SHALL NOT conceal nested changes. Directory validation SHALL refuse incomplete verification after 500,000 entries or 30 seconds of cooperative work. Signatures hash metadata, not file contents, and are not a claim of content-integrity protection against arbitrary filesystem races.

The owned Settings window and sidebar SHALL not close/switch pages while cleanup is running. Partial failures SHALL identify failed items, and results SHALL refresh after the operation. The UI SHALL explain that items are recoverable from Trash and that moving to Trash does not immediately free space.

### Requirement: Capacity Measurement
Primary available volume capacity SHALL use volumeAvailableCapacityForImportantUsage, falling back to raw free capacity and clamping within total. Available includes estimated reclaimable data and SHALL remain distinct from logical selected-file totals and space actually released. The monitor's existing capacity policy SHALL remain unchanged.

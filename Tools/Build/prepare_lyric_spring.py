"""MeowX iOS adaptation of MelismaKit 1.3.0 (kmgcc, AGPL-3.0-only).

Only touch verified source files in this build's isolated SwiftPM
checkout. Never patch an installed package, shared cache or project checkout.
"""
from pathlib import Path
import hashlib
import os
import stat
import subprocess
import sys


REVISION = "a8313e30cb41cde2d37487edbbe121c6defaf6fc"
CHANGES = {
    "View/LyricsView.swift": (
        "ced6fde7c586097882139a5c2d0a90aa693940439ce455346d0398d406d6b18e",
        [
            ("public var configuration = LyricsConfiguration() {",
             """/// MeowX iOS: nil preserves MelismaKit's normal shared solver.
    public var meowXScaleSpring: SpringParameters?
    public var configuration = LyricsConfiguration() {"""),
            ("private var contentToggleReflowPending = false",
             """private var contentToggleReflowPending = false
    // In follow mode the renderer already anchors the sung line at the top.
    // While browsing, the line being read can be far from the playback cue.
    private var meowXReadingAnchor: (row: Int, top: Double)?

    private func meowXBeginAnnotationChange(at now: Double, animated: Bool) {
        guard pendingEntryAnimation == nil, runningEntryAnimation == nil,
              let frame = lastFrame, frame.groups.count == groups.count,
              !touchScroll.ownsOffset else { return }
        var closest = Double.infinity
        let midpoint = Double(bounds.midY)
        for row in frame.groups where row.opacity > 0 && row.y + row.height > 0 && row.y < bounds.height {
            let group = groups[row.index]
            // Read the live spring, not the previous target. A second toggle may
            // arrive halfway through the first. Keep scale, ink and word lift.
            let top = group.y.value(now)
            if animated {
                group.y.snap(top, at: now)
                group.cascadeStart = 0
                group.isReflowing = true
                group.reflowTarget = nil
            }
            let distance = abs(top + row.height * 0.5 - midpoint)
            if interaction.suspended && distance < closest {
                closest = distance
                meowXReadingAnchor = (row.index, top)
            }
        }
    }"""),
            ("        if needsReflow {\n            reflowAnimatesContent =",
             """        if seek || returning || !interaction.suspended || touchScroll.ownsOffset
            || widthChanged || heightOnlyChanged || needsReflow {
            meowXReadingAnchor = nil
        }
        if needsReflow {
            if contentToggleReflowPending && !seek && !returning && !widthChanged
                && !heightOnlyChanged && groups.count == prepared.count && scale == lastScale {
                meowXBeginAnnotationChange(at: now, animated: springEnabled)
            }
            reflowAnimatesContent ="""),
            ("beginIncrementalReflow(focus: snapshot.focus)\n                lastSize",
             "beginIncrementalReflow(focus: meowXReadingAnchor?.row ?? snapshot.focus)\n                lastSize"),
            ("        // UIKit may be carrying a real overscroll past either end.",
             """        // Recompute from the absolute screen coordinate on each batch.
        // Corrections never accumulate and do not generate user-scroll events.
        if let anchor = meowXReadingAnchor, groups.indices.contains(anchor.row) {
            var target = baseOrigin + offsets[anchor.row] - focusOffset
            if configuration.layout.focusAnchor == .center { target -= anchorHeight / 2 }
            if configuration.layout.focusAnchor == .bottom { target -= anchorHeight }
            interaction.offset = target - anchor.top
        }
        if !reflowInProgress { meowXReadingAnchor = nil }
        // UIKit may be carrying a real overscroll past either end."""),
            ("        let oldOffset = interaction.offset",
             "        meowXReadingAnchor = nil\n        let oldOffset = interaction.offset"),
            ("group.setMotion(y: target, scale: targetScale, focused: focused, at: now,",
             """group.setMotion(y: target, scale: targetScale, focused: focused, at: now,
                                accent: scaleEnabled && clock.isPlaying && presentationActive
                                    && !interaction.suspended && !seek && !entryMotionActive
                                    && now >= cascadeUntil && returnSpring == nil
                                    ? meowXScaleSpring : nil,"""),
        ],
    ),
    "Configuration/LyricsConfiguration.swift": (
        "cf8bdb287c53792b3d325a5039163f2085dfdde4773a71e236841fb823edf226",
        [
            ("public var effects = Effects()",
             """public var effects = Effects()
    /// Optional per-word rise, in points. A nil height keeps the stock solver.
    public var meowXWordLiftHeight: Double?
    public var meowXWordLiftSpeed: Double?

    public func meowXWordOffset(elapsed: Double, duration: Double) -> Double? {
        guard let height = meowXWordLiftHeight else { return nil }
        let progress = Curves.clamp(elapsed * (meowXWordLiftSpeed ?? 1) / max(0.01, duration))
        return -height * Curves.easeOut.value(at: progress)
    }"""),
        ],
    ),
    "Rendering/LyricsScene.swift": (
        "3c85e87d569882b6c7d1a9024e130caa5e2e5ad15eb46f05437aa3cd7224d9a2",
        [
            ("local.float = float",
             """// Use the same media time and release as the original sweep.
        // Subtitles, backing vocals and long-note emphasis stay independent.
        if !context.lineTimed, !context.background, !context.reduceMotion,
           let offset = context.config.meowXWordOffset(
               elapsed: riseTime - placement.atom.word.range.start, duration: duration
           ) {
            local.float = offset * lineFallMultiplier
        } else {
            local.float = float
        }"""),
            ("/// Position, scale and focus brightness share one launch and solver.",
             "/// MeowX iOS: keep row movement and brightness independent of lyric emphasis."),
            ("func setMotion(y target: Double, scale size: Double, focused: Bool, at time: Double,",
             """func setMotion(y target: Double, scale size: Double, focused: Bool, at time: Double,
                   accent: SpringParameters?,"""),
            ("scale.retarget(size, at: time, delay: delay, parameters: spring, preserveVelocity: preserveVelocity)",
             """// Use the existing per-row spring track for both line and word timing.
            // Retargeting a held line preserves its state rather than restarting the accent.
            let scaleSpring = accent ?? spring
            scale.retarget(size, at: time, delay: delay, parameters: scaleSpring, preserveVelocity: preserveVelocity)"""),
        ],
    ),
}


def transform(path, original, replacements):
    if hashlib.sha256(original).hexdigest() != CHANGES[path][0]:
        raise RuntimeError(f"Unexpected MelismaKit input: {path}")
    source = original.decode("utf8")
    for before, after in replacements:
        if source.count(before) != 1:
            raise RuntimeError(f"Unexpected MelismaKit anchor: {path}")
        source = source.replace(before, after, 1)
    return source.encode("utf8")


def prepare(derived, verify=False):
    checkouts = derived.resolve() / "SourcePackages" / "checkouts"
    checkout, = [d for d in checkouts.iterdir() if d.name.lower() == "melismakit"]
    if checkout.resolve().parent != checkouts or not (checkout / ".git").exists():
        raise RuntimeError("Expected a private SwiftPM checkout")

    def git(*args):
        return subprocess.check_output(["git", "-C", str(checkout), *args])

    if Path(git("rev-parse", "--show-toplevel").decode().strip()).resolve() != checkout:
        raise RuntimeError("Unexpected package working directory")
    if git("rev-parse", "HEAD").decode().strip() != REVISION:
        raise RuntimeError("Recheck the iOS lyric spring before upgrading MelismaKit")
    for name, (_, changes) in CHANGES.items():
        relative = "Sources/MelismaKit/" + name
        file = checkout / relative
        if file.resolve() != file:
            raise RuntimeError("Unexpected linked source file")
        original = git("show", "HEAD:" + relative)
        updated = transform(name, original, changes)
        current = file.read_bytes()
        if current == updated:
            continue
        if verify or current != original:
            raise RuntimeError(f"Unexpected local changes or missing iOS lyric spring: {relative}")
        # Replace the file, never write through a hard link to a package cache.
        temp = file.with_suffix(".meowx-tmp")
        with temp.open("xb") as stream:
            stream.write(updated)
        # SwiftPM may mark files in its checkout user-immutable on macOS.
        info = file.stat()
        flags = getattr(info, "st_flags", 0)
        immutable = getattr(stat, "UF_IMMUTABLE", 0)
        if flags & immutable:
            if info.st_nlink != 1:
                raise RuntimeError("Refusing to unprotect a shared file")
            os.chflags(file, flags & ~immutable)
        try:
            temp.replace(file)
        finally:
            if flags & immutable:
                os.chflags(file, flags)
    print("MeowX lyric spring", "verified" if verify else "prepared", REVISION)


if __name__ == "__main__":
    prepare(Path(sys.argv[1]), verify="--verify" in sys.argv[2:])

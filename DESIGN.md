# DESIGN.md — NTUT i-Plus 教材與課程影片下載器 (macOS)

## 1. Visual Atmosphere
- **Style:** Native macOS utility with calibrated academic precision ("Daily App Balanced", Density 6/10).
- **Philosophy:** Quiet, dependable desktop workspace. Clear information hierarchy through weight, spacing, and native macOS vibrancy — never decorative gradients or loud chrome.

## 2. Color Calibration
- **Surfaces:** Native macOS semantic colors (`Color(nsColor: .windowBackgroundColor)`, `.controlBackgroundColor`, `.underPageBackgroundColor`) supporting both Light and Dark mode seamlessly without pure `#000000`.
- **Single Primary Accent:** Calibrated Taipei Tech Cobalt (`#1D5B9E` light / `#4C8EDA` dark) — saturation kept below 75%.
- **Timetable Course Palette:** Soft, low-saturation tinted cards (12% opacity fill + 25% border + high-contrast text) deterministically hashed per course ID so weekly schedules are scannable at a glance.
- **Status Semantics:**
  - Downloaded / Completed: Muted Emerald (`#1E8E5A`)
  - Video Stream (`istream`): Warm Amber-Slate (`#B86B11`)
  - Skipped (Already Exists): Neutral Slate (`#6B7280`)
  - Error / Failed: Controlled Crimson (`#C93B3B`)

## 3. Typography Architecture
- **UI Sans:** Native macOS system SF Pro (`Font.system(...)`) with clear scale hierarchy:
  - Window / Page Title: `20pt Semibold`
  - Section Heading: `13pt Semibold` uppercase/muted for sidebar sections
  - Body / Material Title: `13.5pt Regular/Medium`
  - Metadata / Subtitles: `11.5pt Regular` secondary label
- **Tabular & Monospace Numbers:** All course IDs, period numbers, file sizes, transfer speeds, and percentages MUST use `.monospacedDigit()` to prevent horizontal jitter during live downloads.

## 4. Layout & Navigation
- **Primary Frame:** Native `NavigationSplitView` (`minWidth: 1080`, `minHeight: 700`).
  - **Sidebar (`240pt–300pt`):**
    1. Semester Picker + Refresh button at top.
    2. Weekly Timetable (`本學期課表`) primary navigation entry.
    3. Course Name list (`本學期課程`) for direct 1-click access.
    4. Compact footer with student name, live session indicator dot, download directory shortcut, settings, and sign-out.
  - **Detail Workspace:**
    - **Timetable View:** Mon–Fri (expanding Sat/Sun only if courses exist) × Periods 1–N grid; clicking any course cell navigates directly into that course's materials.
    - **Course Materials View:** Sticky action toolbar (search, type filter, select-all, video channel selector defaulting to `channel=2`, primary Download button) + grouped SCORM material list with checkboxes, local download status badges, and inline progress bars.
  - **Download Queue Bar:** Collapsible bottom drawer displaying active/completed/skipped tasks, real-time progress, cancel/retry controls, and one-click "Reveal in Finder".

## 5. Anti-Patterns (Strictly Prohibited)
- No decorative emojis in UI labels, buttons, or headers (use SF Symbols exclusively).
- No neon glows, purple AI gradients, or pure black (`#000000`) backgrounds.
- No fabricated metrics or placeholder statistics.
- No blocking modal alerts for routine download completion; use inline status indicators and the queue drawer.

---
name: apple-ui-design
description: Apply Apple Human Interface Guidelines when designing or refining SwiftUI interfaces for Apple platforms.
---

# Apple UI Design

Use this skill when creating or reviewing an Apple platform interface. Treat the current Apple Human Interface Guidelines (HIG) as the source of truth; this file distills practical rules and is not a substitute for platform-specific guidance.

## Design rules

1. **Lead with the task.** Put the primary purpose and most important action first. Use familiar navigation and standard system controls so users can predict what happens next.
2. **Build a clear hierarchy.** Use semantic text styles, restrained font weights, and secondary colors for supporting information. Keep typefaces and accent colors limited.
3. **Group related content.** Use alignment, spacing, grouped backgrounds, and separators consistently. Prefer whitespace and standard grouped surfaces over decorative panels and strong gradients.
4. **Keep controls recognizable.** Use native buttons, navigation bars, sheets, alerts, lists, and menus where they fit. Give controls concise labels and meaningful accessibility labels or hints.
5. **Make layouts adaptive.** Respect safe areas, support narrow and wide windows, and let content reflow when text grows. Avoid fixed heights that clip Dynamic Type.
6. **Keep content readable.** Maintain sufficient contrast, line lengths, and spacing. Use secondary styles only for genuinely supporting information.
7. **Use materials with purpose.** Materials should distinguish navigation and controls from content; avoid decorative translucency that harms legibility. Use Liquid Glass only where supported and appropriate to the control layer.
8. **Design empty and error states.** Explain what is missing and offer a clear next action. Prefer system unavailable-content patterns and native alerts where suitable.
9. **Respect platform conventions.** Use SF Symbols consistently, preserve expected gestures and dismissal behavior, and avoid reinventing standard interaction patterns.

## SwiftUI implementation checklist

- Prefer `.font(.headline)`, `.font(.title2)`, `.foregroundStyle(.secondary)`, system backgrounds, and native button styles over hard-coded styling.
- Use `NavigationStack`, `List`/`Section`, `ContentUnavailableView`, `.sheet`, and `.alert` when they match the interaction.
- Make tappable rows expose a clear label, sufficient hit area, and a visible affordance.
- Use `ScrollView` for flexible content and cap content width on larger displays when appropriate.
- Check light and dark appearances, larger text sizes, VoiceOver labels, and localization expansion.
- Avoid encoding information with color alone.

## Workflow

1. Inspect the current screen, its code, platform target, and existing interaction behavior.
2. Identify the primary task, content hierarchy, and accessibility or adaptive-layout gaps.
3. Apply the smallest coherent redesign using native components and semantic styles.
4. Preserve existing actions and data flow while improving labels, grouping, and empty/error states.
5. Verify the changed implementation against the project’s supported OS and note any checks that could not be run.

## Apple references

- [Human Interface Guidelines](https://developer.apple.com/design/human-interface-guidelines/)
- [Design principles](https://developer.apple.com/design/human-interface-guidelines/design-principles)
- [Layout](https://developer.apple.com/design/human-interface-guidelines/layout)
- [Typography](https://developer.apple.com/design/human-interface-guidelines/typography)
- [Materials](https://developer.apple.com/design/human-interface-guidelines/materials)
- [Accessibility](https://developer.apple.com/design/human-interface-guidelines/accessibility)

import Foundation

struct WCAGCriterion: Identifiable, Hashable {
    let id: String
    let name: String
    let level: String
    let desc: String
}

/// The same success criteria the desktop app audits against.
let wcagCriteria: [WCAGCriterion] = [
    WCAGCriterion(id: "1.1.1", name: "Non-text Content", level: "A", desc: "All non-text content has a text alternative."),
    WCAGCriterion(id: "1.3.1", name: "Info and Relationships", level: "A", desc: "Structure conveyed through presentation is programmatically determinable."),
    WCAGCriterion(id: "1.4.3", name: "Contrast (Minimum)", level: "AA", desc: "Text has a contrast ratio of at least 4.5:1."),
    WCAGCriterion(id: "1.4.11", name: "Non-text Contrast", level: "AA", desc: "UI components and graphics have 3:1 contrast ratio."),
    WCAGCriterion(id: "1.4.12", name: "Text Spacing", level: "AA", desc: "No loss of content when text spacing is adjusted."),
    WCAGCriterion(id: "2.1.1", name: "Keyboard", level: "A", desc: "All functionality is operable through a keyboard."),
    WCAGCriterion(id: "2.1.2", name: "No Keyboard Trap", level: "A", desc: "Keyboard focus is not trapped."),
    WCAGCriterion(id: "2.4.1", name: "Bypass Blocks", level: "A", desc: "Mechanism to skip repeated blocks of content."),
    WCAGCriterion(id: "2.4.3", name: "Focus Order", level: "A", desc: "Focus order preserves meaning and operability."),
    WCAGCriterion(id: "2.4.7", name: "Focus Visible", level: "AA", desc: "Keyboard focus indicator is visible."),
    WCAGCriterion(id: "2.4.11", name: "Focus Appearance", level: "AA", desc: "Focus indicator meets minimum size and contrast."),
    WCAGCriterion(id: "2.5.3", name: "Label in Name", level: "A", desc: "Accessible name contains visible label text."),
    WCAGCriterion(id: "2.5.8", name: "Target Size (Minimum)", level: "AA", desc: "Target size is at least 24x24 CSS pixels."),
    WCAGCriterion(id: "3.1.1", name: "Language of Page", level: "A", desc: "Default human language is programmatically determinable."),
    WCAGCriterion(id: "3.3.1", name: "Error Identification", level: "A", desc: "Input errors are identified and described in text."),
    WCAGCriterion(id: "3.3.2", name: "Labels or Instructions", level: "A", desc: "Labels or instructions provided for user input."),
    WCAGCriterion(id: "3.3.3", name: "Error Suggestion", level: "AA", desc: "Error correction suggestions are provided when known."),
    WCAGCriterion(id: "4.1.2", name: "Name, Role, Value", level: "A", desc: "UI components have accessible name, role, and state/value."),
    WCAGCriterion(id: "4.1.3", name: "Status Messages", level: "AA", desc: "Status messages can be programmatically determined."),
]

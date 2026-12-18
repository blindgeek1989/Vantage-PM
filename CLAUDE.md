# VantagePM

Electron-based accessible project management app for digital accessibility professionals.
WCAG 2.2 AA targeted. Optimized for JAWS, NVDA, and VoiceOver.

## Build Commands

```
cd "C:\a11y project\accesspm"
npm install                   # install dependencies
npm run build:win             # build Windows installer
npm run start                 # run in dev mode
```

Output installer lands in `dist\VantagePM Setup X.X.X.exe`.
After every build, run the installer before testing — do not test from the unpacked folder.

## Project Structure

```
C:\a11y project\accesspm\
├── src\
│   ├── main.js          — Electron main process, IPC, Google OAuth2, Drive sync
│   ├── preload.js       — contextBridge whitelist
│   └── renderer\
│       ├── index.html   — app shell: HTML structure and CSS only
│       └── renderer.js  — all app JavaScript (loaded via <script src="renderer.js">)
├── assets\              — icon.ico, icon.icns, icon.png
├── package.json         — electron-builder config, productName: VantagePM
├── audit.py             — pre-build audit script (see below)
└── CLAUDE.md            — this file
```

HTML and CSS live in `index.html`. All JavaScript lives in `renderer.js`. There is no bundler or framework.

## Pre-Build Audit

Run before every build. All checks must pass before packaging.

```
cd "C:\a11y project\accesspm"
python audit.py
```

Save this as `audit.py` in the project root:

```python
import re
from collections import Counter

with open('src/renderer/index.html', encoding='utf-8') as f:
    content = f.read()
with open('src/renderer/renderer.js', encoding='utf-8') as f:
    js = f.read()

script_tag   = content.find('<script src="renderer.js">')
script_close = content.find('</script>', script_tag)
body_close   = content.rfind('</body>')
html_close   = content.rfind('</html>')
init_idx     = js.rfind('init();')

order_ok = script_tag < script_close < body_close < html_close and init_idx != -1
ob = js.count('{'); cb = js.count('}')
bt = js.count('`')
funcs = re.findall(r'function (\w+)\s*\(', js)
dupes = {k:v for k,v in Counter(funcs).items() if v > 1}
confirms = len(re.findall(r'(?<!\w)confirm\(', js))
csp_ok = "script-src 'self' 'unsafe-inline'" in content
key = ['nav','init','openAddTask','openEditTask','saveTask',
       'openModalEl','closeModal','announce']
missing = [f for f in key if f'function {f}(' not in js]

checks = {
    'Document order'  : order_ok,
    'Single script'   : content.count('<script') == 1,
    'Brace balance'   : ob == cb,
    'Backticks even'  : bt % 2 == 0,
    'No duplicates'   : not dupes,
    'No confirm()'    : confirms == 0,
    'One init() call' : js.count('init();') == 1,
    'Key functions'   : not missing,
    'CSP allows JS'   : csp_ok,
}

for name, ok in checks.items():
    print(f"{'OK' if ok else 'FAIL'} {name}")

if dupes:       print(f"   Duplicates: {dupes}")
if missing:     print(f"   Missing: {missing}")
if ob != cb:    print(f"   Braces: {ob} open / {cb} close")

all_ok = all(checks.values())
print(f"\nVERDICT: {'PASS - safe to build' if all_ok else 'FAIL - fix before building'}")
```

## Critical Code Rules

### Structure
- index.html must have exactly one `<script src="renderer.js">` tag
- That script tag must appear after all HTML modals and close before `</body>`
- All JavaScript lives in `renderer.js` — never add inline `<script>` blocks to index.html
- `init()` must be called once, as the very last statement in renderer.js
- Order at end of index.html: `</script>` then `</body>` then `</html>`

### JavaScript (renderer.js)
- Zero duplicate functions — never define the same function name twice
- Zero native confirm() calls — always use the confirm-modal alertdialog
- Zero stale aliases — never leave const _foo_v6 = foo patterns in the file
- Braces must balance exactly
- All template literals must be closed — backtick count must be even
- No orphaned code, no commented-out dead functions

### Accessibility (non-negotiable)
- All decorative emoji must use: <span aria-hidden="true">emoji</span>
- Nav icons already have aria-hidden="true" on .nav-icon spans — keep it
- Every modal: role="dialog", aria-modal="true", aria-labelledby
- Destructive modals: role="alertdialog" not role="dialog"
- Every form input needs a label with matching for and id
- Required fields: aria-required="true" plus a visible error span with role="alert"
- All dynamic updates go through announce() for NVDA and JAWS
- Focus returns to trigger element when modal closes
- Modals trap focus via trapFocus()

### Settings system
- All settings changes go through setPending(key, value) — never save directly
- Save/Cancel bar appears via updateSaveBar() when settingsHasChanges is true
- Exceptions that save immediately: Drive sign-in, folder selection, custom statuses
- cancelSettings() reverts via settingsSnapshot

### Adding new features
1. Search for existing functions with the same name before writing new ones
2. Inline changes into existing functions — do not create _originalName aliases
3. If two definitions end up in the file, remove the first and keep the most complete
4. Run audit.py after every change

## Version History

| Version | Key changes |
|---------|-------------|
| v10.1.0 | Usability: reduced announcement noise (shorter modal/timer/settings announces), ? shortcut + Shortcuts button in topbar, Wrap Up button in task modal (stops timer, marks done, saves in one action) |
| v9.8.0  | Streamlined nav (More toggle), contextual action slot, Actions overflow menu, redesigned dashboard, collapsible task modal sections, ARIA toolbar preset bar, agingThresholdDays persistence fix, attachment javascript: URI blocked |
| v9.7.1  | Electron security hardening (removed sandbox:false), JAWS aria-busy race fix, force-renderer-accessibility restored |
| v9.6.0  | In-app feedback to GitHub Issues, settings combobox announcement fix, JAWS dialog heading focus, JAWS element-list inert+aria-hidden, accessibility tree enabled before JAWS detection |
| v9.5.1  | JAWS dialog focus pattern (overlay tabindex=-1), virtual cursor containment, 700ms focus timeout, setup modal 500ms delay, onboarding mode selector redesign, focus trap fixed for fixed-position overlays |
| v9.5.0  | Screen reader navigation overhaul (main content before sidebar), inert on background elements, phantom iframe removed, tablist arrow-key nav, skip-to-nav link |
| v9.4.0  | Two-mode welcome wizard (Digital Accessibility / Project Management), PM mode hides WCAG audit, JAWS virtual cursor fix (role=document on main content), settings persistence fix |
| v5.0.0  | Settings Save/Cancel, task templates, custom statuses, bulk actions, color labels, onboarding |
| v5.1    | Theme switching fix, onboarding copy updated to be organization-agnostic |
| v6.0.0  | Task timer with 15-min billing rounding, quick capture, natural language due dates |
| v7.0.0  | Project health dashboard, time summary, task aging alerts, workload balancing, team notes, SR conflict detector, session summary |
| v7.4    | Script block moved to before </body> — confirmed working build |
| v8.0.0  | Role-based views, priority escalation, time goals per project, end of day checklist, velocity tracking |
| v9.4.0  | Two-mode welcome wizard (Digital Accessibility / Project Management), PM mode hides WCAG audit, JAWS virtual cursor fix (role=document on main content), settings persistence fix |
| v9.3.0  | Calendar day navigation, WCAG bulk-mark unset, New Project inside task modal, template name pre-fill, session summary opt-in TTS, screen reader navigation fix |
| v9.2.0  | Tester persona Quick Setup on Onboarding, role-change warning dialog, Done button on Due Today widget, Mark 100% button, author pre-fill, Log Time in Tasks view |
| v9.1    | Undo for deletes, batch time log, WCAG print report, Alt+1-9 preset shortcuts, Escape closes row menus, global search includes notes, JS split to renderer.js |
| v9.0.0  | Persona setup wizard, filter presets, task pinning, CSV import, team table redesign |
| v8.1    | Add Task button fixed (stale alias removed), all decorative emoji hidden from screen readers |

## Common Error Meanings

| Error in electron.txt | Cause | Fix |
|-----------------------|-------|-----|
| Unexpected token < | HTML tag inside renderer.js | Move the HTML to index.html |
| nav is not defined | init() failed — script block broken | Check script block structure and order |
| _foo is not defined | Stale alias left in code | Remove the const _foo = foo line |
| Build produces wrong version | Old package.json still in place | Re-copy package.json from the zip |

## Google Drive Setup (one-time)

1. Go to console.cloud.google.com and create a project
2. Enable the Google Drive API
3. Create OAuth 2.0 credentials — choose Desktop app type
4. Add http://localhost:42813 as an authorized redirect URI
5. Set environment variables: GOOGLE_CLIENT_ID and GOOGLE_CLIENT_SECRET

## Developer Notes

- Aaron uses NVDA and JAWS on Windows, VoiceOver on Mac and iOS — CPACC certified
- Project must stay at C:\a11y project\accesspm — OneDrive paths cause build failures
- Standard update process: xcopy src, copy package.json, npm run build:win, run installer
- To read build output: notepad "C:\a11y project\build.txt"
- To enable Electron logging: dist\win-unpacked\VantagePM.exe --enable-logging > electron.txt 2>&1

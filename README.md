<p align="center">
  <a href="https://ziad-nasreldin.github.io/Backshift/"><img src="docs/banner.png" alt="Backshift. Gibberish typed in the Arabic layout is struck out in red. Below it, in blue, the word that was meant: hello." width="100%"></a>
</p>

<p align="center">
  <a href="https://github.com/Ziad-NasrEldin/Backshift/releases/latest/download/Backshift.dmg"><b>Download for Mac</b></a>
  &nbsp;·&nbsp;
  <a href="https://ziad-nasreldin.github.io/Backshift/">Try it in your browser</a>
  &nbsp;·&nbsp;
  <a href="https://github.com/Ziad-NasrEldin/Backshift/releases">Releases</a>
</p>

<p align="center">
  <a href="https://github.com/Ziad-NasrEldin/Backshift/actions/workflows/ci.yml"><img src="https://github.com/Ziad-NasrEldin/Backshift/actions/workflows/ci.yml/badge.svg" alt="CI status"></a>
</p>

You type a sentence, look up, and it says `اثممخ`. The right keys, in the wrong keyboard layout.

Double-tap <kbd>Shift</kbd>. Backshift turns it into `hello` where it stands and switches the layout, so the next word is right too. It works in any Mac app where you can type, it's free, and it has no network code.

## Install

1. Download [Backshift.dmg](https://github.com/Ziad-NasrEldin/Backshift/releases/latest/download/Backshift.dmg), open it, and drag Backshift into Applications.
2. Open it and turn on **Accessibility** when macOS asks. Backshift needs it to see which keys you pressed and to type the fix.
3. Double-tap <kbd>Shift</kbd> on the practice slip.

Needs macOS 14 or later, on Apple silicon or Intel. The app is signed and notarized by Apple.

## What it does

| You typed | You get | |
| --- | --- | --- |
| `On my way. سثث غخع شف سثرثى` | `On my way. See you at seven` | One double-tap fixes the whole slip and stops at text that already reads fine. |
| `خخي ةخقىهىل` | `Good morning` | Apple's Arabic layout types nothing for Shift+G. Backshift saw the key, so the capital comes back. |
| `قهلاف` | `right` | On PC Arabic, `لا` is either B, or G then H. It keeps the reading that is a word. |
| `ghbdtn` | `привет` | Works in both directions, with every alphabet layout you have turned on. |

- **Double-tap again** to try your next layout, and once more to get the original back.
- **Select text** first to fix exactly that, even if you typed it yesterday.
- **Keep typing** during a fix. Your keys wait, then land after it in the new layout.
- **Smart switch** (off by default) fixes a slip when you press Space. Names, links and code stay as typed.
- **Spelling** (off by default) fixes clear typos the same way.
- **Per-app rules** set terminals and code editors to double-tap only, or turn Backshift off in an app.

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/menu-dark.png">
    <img src="docs/menu-light.png" alt="The Backshift menu, showing the last fix, the two layouts, and the Smart switch and Spelling switches" width="320">
  </picture>
  &nbsp;&nbsp;
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/settings-dark.png">
    <img src="docs/settings.png" alt="Backshift settings" width="510">
  </picture>
</p>

## Privacy

An app that sees your keys should be easy to check, so this one is small and has no dependencies.

- There is no network code. `grep -rE "URLSession|NWConnection|CFNetwork|socket" Sources` finds nothing.
- Recent keys are kept in memory only, and forgotten when you click, move the caret or change apps.
- Password fields are skipped.
- Dictionary lookups use the spelling dictionaries that come with macOS.

## How it works

Most converters look at the text and swap letters. That can't bring back a letter that was never typed, or tell `لا` from `لا`. Backshift remembers the **keys** and reads them again through another layout, using the layout tables in macOS itself.

It then deletes the slip and types the fix, the way you would. Undo keeps working and the clipboard isn't used. The exceptions are long fixes and ones with line breaks, which are pasted, and apps that don't share their selection, where it is copied. Your clipboard is put back afterwards.

| Folder | What's inside |
| --- | --- |
| [`Sources/BackshiftCore`](Sources/BackshiftCore) | Layout tables, conversion, and the decisions about what is a slip |
| [`Sources/Backshift`](Sources/Backshift) | The app: key events, typing fixes, menu, settings |
| [`Sources/backshift-e2e`](Sources/backshift-e2e) | The end-to-end test |
| [`site`](site) | The landing page, plain HTML, CSS and JavaScript |

### Limits

- Chinese, Japanese and Korean input methods aren't converted. They compose text instead of mapping keys to letters.
- Smart switch needs a macOS dictionary for both languages. If one hasn't been downloaded, it stays out of the way and double-tap still works.
- JetBrains apps use a double Shift for search, so Backshift is off there until you turn it on.

## Build it

You need Xcode 16 or later.

```sh
scripts/build.sh    # dist/Backshift.app
scripts/dmg.sh      # dist/Backshift.dmg
swift test          # unit tests
```

The end-to-end test presses real keys and reads the result back from TextEdit, Safari and Terminal:

```sh
swift build
.build/debug/backshift-e2e --app dist/Backshift.app --direct
```

It types on your real keyboard stream, so leave the Mac alone for about two minutes. Your terminal needs Accessibility access, and the ABC and Arabic layouts must be on. CI installs the app from the DMG and runs the same test on macOS 15 and macOS 26.

Bug reports and pull requests are welcome. For a wrong fix, include your layouts, what you typed and what you meant.

## Credits

The idea comes from [TypeCorrect](https://typecorrect.com). Backshift's code and design are its own. The site uses [Archivo](https://github.com/Omnibus-Type/Archivo) and [Rubik](https://github.com/googlefonts/rubik), both under the Open Font License.

[MIT license](LICENSE)

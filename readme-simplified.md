# GeckoView for macOS, explained simply

This is the short, plain-language version. The detailed, technical version is in [README.md](README.md).

## What is this project?

**It lets a Mac app show real web pages inside its own window, using Firefox's engine.**

Think of a Mac app that has a button, a list and, somewhere in the middle, a box that shows a website: a help
page, a login screen, an online dashboard. That box is called a *web view*. Apple provides one (WebKit, the engine
behind Safari). This project provides another: one built from **Gecko**, the engine inside Firefox.

You might want that if you need a web view that behaves the same everywhere, follows Firefox's privacy rules, or
needs something Safari's engine can't do.

## Where does it come from?

Mozilla (the makers of Firefox) already built an "embeddable" version of Gecko for Android phones, called
**GeckoView**, and a first version for iPhones. Nothing like that officially exists for Mac apps.

This project takes the iPhone version as a starting point and makes it work on the Mac. It is a **prototype**: it
works, but it is not a finished product you would ship to customers today.

## What can it do right now?

* Open a web page inside a window that your own app controls.
* Load real websites (secure connections, fonts, colors and layout all work).
* Tell your app what is happening: "a page started loading", "it finished", "the address changed".
* React to the keyboard and mouse: typing, clicking, scrolling, copy and paste, undo, Tab to move between fields,
  selecting text, and right-clicking a link.
* Handle foreign-language typing (Japanese, Chinese and so on) correctly, including the little pop-up that
  suggests characters.
* Show the dialogs web pages ask for (alerts, confirmations, dropdowns, file choosers).
* Be used from five programming languages: **Swift**, **SwiftUI**, **C**, **Rust** and **Python**.
* Be bundled into a ready-to-use package for other developers, and installed the usual way in each language: as a
  Swift package, a Rust crate or a Python wheel (the engine itself still has to be copied into your app).

Each language has a small example app in the `examples/` folder. They all open the same built-in test page by default: a long page with every kind of text, link, form field and
dialog button, handy for checking that everything works.

## What does it *not* do yet?

* **A few pop-up dialogs are still unproven.** Web pages can ask for "OK / Cancel" boxes, dropdown menus, colour and
  date pickers, "choose a file" windows and password sign-in boxes. An app can answer these itself or use
  ready-made standard Mac dialogs, and nearly all of them have been tested. Two are not: picking a real file in the
  file window (only cancelling was tested) and the "this page redirected you" warning.
* **Dragging and dropping**, printing, downloads, full-screen video and accessibility features (such as screen
  readers) have not been tried.
* **It is not "finished" for release.** There is no Apple notarization (the stamp that lets people open an app
  downloaded from the internet without warnings), and one security feature (sandboxing of some bundled libraries) is switched off in this build. The web content itself now runs in a restricted sandbox and there is no automatic updater. Both have
  to be dealt with before giving it to real users.
* It has only been tested on one Apple-silicon Mac. Other Macs are likely, but not proven, to work.

## How does it work? (the idea, without the jargon)

Imagine a **restaurant**:

| In the restaurant | In this project |
|---|---|
| The **kitchen** does the real work but is out of sight | **Gecko**, Firefox's engine, loads and draws web pages |
| The **dining room** is what guests see | **Your app's window**, which shows the finished page |
| The **waiter** carries orders and dishes back and forth | The **GeckoView layer**, which passes messages between your app and Gecko |
| The **menu** lists what you can ask for | The **API**: simple commands such as "open this address", "go back", "reload" |

So a developer does not need to understand Gecko. They ask for things using the menu, and the waiter takes care of
the rest.

### What happens when you open a page

1. **Your app starts Gecko.** Gecko takes charge of the app's main loop (the part that keeps a program alive and
   listening for clicks).
2. **Your app asks for a "session"**, which is like one browser tab.
3. **Gecko prepares a hidden window**, draws the page there, and then **hands the picture area over to your app**
   to place wherever it wants.
4. **You say "load this address".** Gecko downloads the page, draws it, and tells your app how it is going.
5. **When you click or type**, your app's window receives it as usual, and the layer passes it along to Gecko.

The "hidden window" in step 3 is a trick: Gecko normally insists on owning a whole window, like a browser does. So
it is given a window that is never shown, and only its drawing surface is borrowed for your app.

### Why is it split into several processes?

Just like Firefox, a page runs in a separate small program (a "helper"), apart from your app. If a page crashes or
misbehaves, your app keeps running. These helpers must sit **inside your app's folder**, which is why packaging
copies a whole engine (about 300 MB) into the app.

## How is the project organised?

| Folder | What is in it, in one line |
|---|---|
| `firefox/` | A copy of Firefox's source code, with our changes added (this is the "kitchen") |
| `patches/` | **Only our changes**, saved as a single file, so anyone can rebuild them on another Mac |
| `tools/` | Scripts that set everything up, build the package, and sign it |
| `examples/` | Small sample apps in Swift, SwiftUI, C, Rust and Python, plus a minimal web browser with bookmarks |
| `bindings/` | The Rust and Python "adapters" that let those languages talk to GeckoView |
| `docs/` | The original plan and a log of what was done |
| `dist/` | The finished package for developers (created by a script, not stored in git) |

## Can I try it?

You need a Mac with Apple silicon, the full **Xcode** app, and a lot of patience: the first build downloads about
6 GB and takes around 15 minutes or more. The step-by-step instructions are in [README.md](README.md) under
"Setting it up on another Mac". In short:

1. Install Xcode.
2. Run the setup script (it downloads Firefox's code and adds our changes).
3. Run the build.
4. Run an example app and watch a web page appear in a window.

## A few words explained

* **Engine**: the part of a browser that turns a web address into a picture on your screen.
* **Gecko**: Firefox's engine. (Safari uses WebKit; Chrome uses Blink.)
* **Web view**: a box inside an app that shows a web page.
* **Embedding**: putting something inside a bigger thing. Here: putting a web page inside an app.
* **API**: a list of commands a program offers to other programs ("load this", "go back").
* **Patch**: a file that lists exactly which lines to change in someone else's code.
* **Signing / notarization**: Apple's way of confirming that an app comes from a known developer and has not been
  tampered with.
* **Prototype**: a working first version, built to prove an idea, not yet polished for everyone.

## The honest summary

It works. You can build a Mac app that shows real websites using Firefox's engine, in five different languages, and
the basics (typing, clicking, scrolling, foreign-language input) behave properly. What is missing is the finishing
work: web-page dialogs, a few untested features, and the official stamps Apple needs before the app can be handed
to the public.

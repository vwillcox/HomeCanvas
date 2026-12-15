# HomeCanvas on Weblate

Besides pull requests, HomeCanvas can be translated in the browser on
[Hosted Weblate](https://hosted.weblate.org/engage/homecanvas/). Weblate
writes only people's packs, `assets/l10n/people/<code>.arb`, and sends them
in a pull request, which the same checks run on and the maintainer merges.
This page covers how it's set up and how to look after it. Translators need
[TRANSLATING.md](../TRANSLATING.md) instead.

## How it fits

The Weblate project has two components, both translated from
`l10n/en-GB.arb`:

| Component | Files | |
|---|---|---|
| **App** (`app`) | `assets/l10n/people/*.arb` | What translators work on. |
| **AI translation** (`ai-translation`) | `assets/l10n/*.arb` | Read-only. It's there so the AI's words come up as suggestions, to take or correct. |

Each has its own clone of the repository. App uses the Weblate GitHub app,
which opens its pull requests; the AI's component uses plain Git, never
pushes, and hears about pushes through a webhook. They can't share a clone:
Weblate shares one by itself between components that use the same
repository the same way, and then reports `l10n/en-GB.arb`, the base file
of both, as a **Duplicated file mask**, an error that can't be dismissed.

What the repository does to fit Weblate:

- Every language has a people's pack, even an empty one, so Weblate lists
  them all from the start.
- An empty string counts as untranslated: that's what Weblate writes when
  someone clears one.
- An out-of-date mark records the translation it marked, and stops counting
  once the words change, because Weblate keeps the mark when someone edits
  the string.

ARB files can't store **Needs editing**, so the project's translation
quality filter keeps those strings on Weblate: a string marked that way is
left out of Weblate's commits, and the file keeps its last finished words,
until someone finishes it.

What Weblate can't do here:

- It can't change `@@x-translators`. Translators are named in Weblate's
  commits and on its page; anyone who wants to be in the pack's list too
  asks, and the maintainer adds them.
- When the British changes, a translation that is still right can't be
  confirmed there without changing it. The maintainer deletes the mark.

## Setting it up

Do this straight after merging the pull request that brought this page.
Weblate needs the empty packs it added, and until the project exists, the
Weblate links in TRANSLATING.md and the README lead nowhere.

### 1. The project

1. Sign in at [hosted.weblate.org](https://hosted.weblate.org) with GitHub.
2. Add a new translation project:
   - **Project name:** HomeCanvas
   - **URL slug:** `homecanvas`. The links in the repository use it.
   - **Project website:** `https://gethomecanvas.com`
3. Hosted Weblate starts a new project on a trial. Ask for the **Libre
   plan**, which is free for a public project under a libre licence, from
   the project's billing page; a person at Weblate approves it. Libre allows
   160,000 hosted strings, and this setup uses about 70,000 (2,849 strings
   in 12 languages, in each of the two components).
4. In the project's settings:
   - **Access control:** Public.
   - **Translation instructions:**

     ```
     Read [TRANSLATING.md](https://github.com/vwillcox/HomeCanvas/blob/main/TRANSLATING.md) first: the rules, and the words already chosen for your language.

     - The AI's translation is under Automatic suggestions, marked homecanvas/ai-translation. Take it as it is if it's right (that counts as checked by a person), or correct it.
     - Not sure of one? Save it as "Needs editing": it stays here, out of the app, until someone finishes it.
     - Keep every {placeholder}, plural case and HTML tag exactly as in the British English.
     ```

   - **Translation license:** MIT License. The Libre plan needs one.
   - **Adding new translation** (Workflow; untick *Inherit from workspace*
     above it first): Contact maintainers. A new language needs a line in
     `kLanguages` as well as a file, so it's added by hand (see
     [Adding a language](../TRANSLATING.md#adding-a-language)).
   - **Enable reviews:** off. The pull request is the review.
   - **Translation quality filter:** Skip translations marked as needing
     editing.
   - **Translation memory:** leave the project's own on, as it is by default.
5. **Connect GitHub account** from the workspace, and install the Hosted
   Weblate app on your GitHub account with access to the HomeCanvas
   repository only. For the App component, Weblate then clones it, hears
   about pushes, and opens pull requests through the app, with no token to
   set up.
6. In your Weblate profile's **Notifications**, watch the project, with new
   comments and requests for new languages turned on. Translators are asked
   to say in a comment when an out-of-date string is still right.

### 2. The App component

Add a component to the project from the **From GitHub** tab, choosing
`vwillcox/HomeCanvas`, then check every setting below. Weblate guesses most
of them, but not the JSON settings, and its default indentation of 4 spaces
would rewrite every line of every pack.

| Setting | Value |
|---|---|
| Component name, URL slug | App, `app` |
| Version control system | GitHub (via Weblate GitHub app), which the From GitHub tab sets |
| Source code repository | `https://github.com/vwillcox/HomeCanvas.git` |
| Repository branch | `main` |
| Pull requests | The app sets the push branch, and they come from Weblate's fork. **Pull request labels:** `translation`. **Merge pull requests automatically:** off. |
| File format | ARB file |
| File mask | `assets/l10n/people/*.arb` |
| Monolingual base language file | `l10n/en-GB.arb` |
| Edit base file | Off: it's written from the code. |
| Template for new translations | Empty |
| Source language | English (United Kingdom) |
| File format parameters | JSON indentation **2**, indentation style **spaces**, sort JSON keys **Do not sort** |
| Translation flags | `safe-html`, so HTML in a translation is checked, and `ignore-inconsistent`, so a string worded differently from the AI's isn't flagged |
| Allow translation propagation | Off, so a translation is never copied into the AI's component |
| Manage strings | Off: strings come from the code. |
| Push on commit | On |
| Age of changes to commit | 24 hours (the default) |

Then, under the component's **Add-ons**, install **Remove blank strings**,
which keeps empty strings out of the files.

### 3. The AI's component

Add a second component from the **From version control** tab. Choose plain
**Git**, not the GitHub app: with the app, Weblate shares App's clone (see
[How it fits](#how-it-fits)).

| Setting | Value |
|---|---|
| Component name, URL slug | AI translation, `ai-translation` |
| Version control system | Git |
| Source code repository | `https://github.com/vwillcox/HomeCanvas.git` |
| Repository branch | `main` |
| Repository push URL | Empty: it never pushes. |
| File format | ARB file |
| File mask | `assets/l10n/*.arb` (it doesn't reach into `people/`) |
| Monolingual base language file | `l10n/en-GB.arb` |
| Edit base file | Off |
| File format parameters | As App's |
| Language filter | `^(?!(en-US)$).+$`. American English is a handful of spellings, not a language to check. |
| Source language | English (United Kingdom) |
| Adding new translation | Disable adding new translations (untick *Inherit from project* above it first) |

Wait until it has read all 13 files, then in its settings:

| Setting | Value |
|---|---|
| Translation flags | `read-only, ignore-inconsistent, safe-html` |
| Turn on suggestions | Off |
| Allow translation propagation | Off |
| Manage strings | Off |

Saved while it's still reading the files, they can be overwritten. The
`read-only` flag stops every edit at once, though each string still says
**Translated**. Nobody can edit it, and it has nowhere to push, so it never
commits anything.

Of its alerts, dismiss two: **Outbound translation delivery is manual**,
which is the point, and the offer to **migrate to the Weblate GitHub App**,
which would share App's clone again.

Last, so that it hears about pushes, add a webhook to the repository on
GitHub (**Settings → Webhooks → Add webhook**):

- **Payload URL:** `https://hosted.weblate.org/hooks/github/`
- **Content type:** `application/json`
- **Which events:** just the push event

App doesn't need it: the GitHub app tells App, and Weblate leaves app
components out of plain webhooks.

### 4. Try it before saying so

1. In App → French, open any string. Under **Automatic suggestions**, the
   AI's French comes first, marked `homecanvas/ai-translation`; it's also
   under **Other occurrences**. If it isn't there, check that Weblate
   Translation Memory is turned on among the project's automatic
   suggestions.
2. Translate one string, then under **Repository maintenance** choose
   **Commit** and **Push**. A pull request opens from Weblate's fork,
   labelled `translation`.
3. On it: only `assets/l10n/people/fr.arb` has changed, still indented by
   2 spaces, and the translation checks pass. GitHub may hold the first run
   until you approve it.
4. Merge it with **Create a merge commit** (see below). Both components'
   **Repository updates are pulled manually** warnings go once each has
   heard about a push.

The badge in the README shows the App component's progress once the project
is public.

## Looking after it

- **Weblate's pull request.** There is one at a time, from Weblate's fork,
  and it gathers more commits until it's merged. Its checks' summary lists
  every string changed beside the British, as for anyone else's. Merge it
  with a merge commit, never squash or rebase: Weblate then recognises its
  own commits on `main`. If it gets stuck after a squash, use **Reset and
  reapply translations** under Repository maintenance.
- **Strings change in the code.** `L10N_WRITE=1` changes people's packs too
  (marks, and strings the app no longer has), so merge Weblate's open pull
  request first. If it has changes not yet committed, **Commit** and
  **Push** them, or **Lock** the component while you work and unlock it
  after. Weblate takes in `main` on each push.
- **The AI's packs change.** Nothing to do: the webhook brings them in. If
  the suggestions look stale, choose **Update** under the AI translation
  component's Repository maintenance, and check the webhook's recent
  deliveries on GitHub.
- **A new language.** Add it as TRANSLATING.md says, with its empty people's
  pack, and merge. Weblate finds the file on its next update.
- **Credits.** Weblate's commits name each translator. Add to
  `@@x-translators` anyone who asks to be named on the panel.
- **Stopping.** Delete the project on Weblate, remove the webhook and the
  Hosted Weblate app on GitHub, and take out the links: the README's badge
  and sentence, the Weblate parts of TRANSLATING.md and CONTRIBUTING.md,
  `.github/ISSUE_TEMPLATE/config.yml`, and `assets/l10n/people/README.md`.
  The rest works without it.

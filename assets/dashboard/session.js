/* Signing in to the panel's pages. The pages themselves are open to the
   home network, but nothing they ask the panel for is answered until this
   browser has signed in: the panel shows a code on its own screen, and it
   is typed in here. Loaded by every page with <script src="/session.js">,
   after i18n.js, whose words it uses.

   A request the panel turns away for want of signing in waits while this
   browser signs in, and is then sent again — so a page carries on from
   where it was, unsaved changes and all, without knowing it happened. */

const sendAsIs = window.fetch.bind(window);

/* The sign-in being shown, which every request turned away waits for. */
let signingIn = null;

/* How many times this page has signed in, so a request turned away just
   before it did is sent again rather than asking a second time. */
let signIns = 0;

window.fetch = async (input, init) => {
  const before = signIns;
  const r = await sendAsIs(input, init);
  if (r.status !== 401 || !askedOfPanel(input)) return r;
  if (signIns === before) await signIn();
  return sendAsIs(input, init);
};

/* The panel's own answers — but not signing in's, where 401 is a wrong
   code. */
function askedOfPanel(input) {
  const url = new URL(input instanceof Request ? input.url : String(input), location.href);
  return url.origin === location.origin && !url.pathname.startsWith("/api/session");
}

/* Shows the way in, and settles once this browser is signed in. */
function signIn() {
  return signingIn ??= showSignIn().finally(() => { signingIn = null; });
}

/* What an add-on's page is swapped for in a browser not signed in
   (signed_out.html): signs in, then goes back for the page. */
async function signInHere() {
  await loadWords();
  try {
    // Signed in after all: a link followed from another site arrives
    // without the cookie, which is SameSite=Strict — going again from here
    // sends it. Once only, in case this browser will not send it at all.
    const r = await sendAsIs("/api/session");
    const back = Number(sessionStorage.getItem("hc.cameBack") || 0);
    if ((await r.json()).signedIn && Date.now() - back > 10000) {
      sessionStorage.setItem("hc.cameBack", String(Date.now()));
      return location.replace(location.href);
    }
  } catch {
    // Asked below, as if not signed in.
  }
  await signIn();
  location.replace(location.href);
}

const SIGN_IN_FORM = `
<form>
  <h2 data-t="web.session.title">Sign in to the panel</h2>
  <p data-t="web.session.why">This page shows and changes what is on the panel, so this browser has to sign in first, once. The panel shows a code on its own screen to sign in with.</p>
  <button type="button" class="ask primary" data-t="web.session.showCode">Show a code on the panel</button>
  <label for="hcSignInCode" data-t="web.session.typeIt">Then type the code it shows</label>
  <div class="row">
    <input id="hcSignInCode" inputmode="numeric" autocomplete="one-time-code" maxlength="9" placeholder="123 456" spellcheck="false">
    <button type="submit" data-t="web.session.signIn">Sign in</button>
  </div>
  <p class="status" role="status"></p>
</form>`;

function showSignIn() {
  return new Promise((done) => {
    addSignInStyle();
    const box = document.createElement("div");
    box.className = "hc-signin";
    box.innerHTML = SIGN_IN_FORM;
    translatePage(box);
    document.body.append(box);
    const input = box.querySelector("input");
    const say = (text, bad) => {
      const status = box.querySelector(".status");
      status.textContent = text;
      status.classList.toggle("bad", !!bad);
    };
    const unreachable = () => say(t("web.session.unreachable", "Could not reach the panel."), true);

    box.querySelector(".ask").onclick = async () => {
      try {
        const r = await sendAsIs("/api/session/code", { method: "POST" });
        const d = await r.json().catch(() => ({}));
        if (r.status === 429) {
          return say(t("web.session.wait", "A code was asked for a moment ago. Ask again in {n} seconds.", { n: d.wait }), true);
        }
        if (!r.ok) return unreachable();
        say(t("web.session.shown", "The panel is showing a code for the next two minutes."));
        input.focus();
      } catch {
        unreachable();
      }
    };

    box.querySelector("form").onsubmit = async (e) => {
      e.preventDefault();
      const code = input.value.replace(/\s/g, "");
      if (!code) return input.focus();
      try {
        const r = await sendAsIs("/api/session", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ code }),
        });
        const d = await r.json().catch(() => ({}));
        if (r.ok) {
          box.remove();
          signIns++;
          return done();
        }
        input.select();
        if (r.status === 401) {
          say(t("web.session.wrong", "That isn’t the code on the panel. {n, plural, one{One more try} other{# more tries}} before it stops working.", { n: d.triesLeft }), true);
        } else if (r.status === 410) {
          say(t("web.session.gone", "That code has run out. Ask the panel for another."), true);
        } else {
          unreachable();
        }
      } catch {
        unreachable();
      }
    };

    box.querySelector(".ask").focus();
  });
}

/* Its own look, the same on every page: over whatever the page is, which
   stays as it was underneath. */
function addSignInStyle() {
  if (document.getElementById("hcSignInStyle")) return;
  const style = document.createElement("style");
  style.id = "hcSignInStyle";
  style.textContent = `
    .hc-signin { position: fixed; inset: 0; z-index: 2147483647; display: grid; place-items: center;
      padding: 16px; background: rgba(6, 8, 12, .74); backdrop-filter: blur(6px);
      font: 15px/1.5 system-ui, -apple-system, "Segoe UI", Roboto, sans-serif; color: #eef1f6; }
    .hc-signin form { box-sizing: border-box; width: min(440px, 100%); margin: 0; padding: 20px;
      background: #171a22; border: 1px solid #262b36; border-radius: 14px; box-shadow: 0 20px 60px rgba(0, 0, 0, .5); }
    .hc-signin h2 { margin: 0 0 8px; font-size: 19px; color: #eef1f6; text-transform: none; letter-spacing: 0; }
    .hc-signin p { margin: 0 0 14px; color: #9aa3b2; font-size: 14px; }
    .hc-signin label { display: block; margin: 16px 0 6px; color: #9aa3b2; font-size: 13px; }
    .hc-signin button, .hc-signin input { box-sizing: border-box; font: inherit; color: #eef1f6; min-height: 44px;
      border-radius: 9px; border: 1px solid #262b36; padding: 10px 14px; background: #212734; margin: 0; }
    .hc-signin button { cursor: pointer; }
    .hc-signin button.primary { width: 100%; background: #7dd3fc; color: #06232e; border-color: transparent; font-weight: 600; }
    .hc-signin .row { display: flex; gap: 10px; }
    .hc-signin input { flex: 1; min-width: 0; width: auto; background: #0f1219; font-size: 20px;
      letter-spacing: .2em; text-align: center; font-variant-numeric: tabular-nums; }
    .hc-signin .status { min-height: 1.5em; margin: 12px 0 0; }
    .hc-signin .status.bad { color: #f87171; }`;
  document.head.append(style);
}

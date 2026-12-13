"""Tests for what the installer decides.

Run from the repository root:  python3 -m unittest deploy/installer/test_plan.py

No terminal, no network and no config of yours: plan.py is plain functions.
"""
import json
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(__file__))
import homecanvas_setup as setup  # noqa: E402
import plan  # noqa: E402

CAT = plan.Catalogue()

WPCTL = """PipeWire 'pipewire-0' [1.4.2, pi@homecanvas, cookie:1062180111]
 └─ Clients:
        33. WirePlumber                         [1.4.2, pi@homecanvas, pid:1135]

Audio
 ├─ Devices:
 │      49. Built-in Audio                      [alsa]
 │      84. Webcam C270                         [alsa]
 │
 ├─ Sinks:
 │  *   75. Buildwin Media-Player Analog Stereo [vol: 1.00]
 │
 ├─ Sources:
 │      48. Buildwin Media-Player Mono          [vol: 1.00]
 │  *   87. Webcam C270 Analog Stereo           [vol: 1.00]
 │
 ├─ Filters:
 │
 └─ Streams:
        82. pw-record

Video
 ├─ Devices:
 │      85. HD Webcam C270: HD Webcam C270      [libcamera]
 ├─ Sources:
 │  *   99. HD Webcam C270 (V4L2)
"""


class TheCatalogue(unittest.TestCase):
    def test_presets_and_extras_name_real_widgets(self):
        for group in (CAT.presets, CAT.modules):
            for item in group:
                for t in item.get("widgets", []):
                    self.assertIn(t, CAT.widgets, f"{item['id']}: {t}")

    def test_every_widget_is_in_a_category_it_is_shown_under(self):
        shown = {w["type"] for _, ws in CAT.by_category() for w in ws}
        self.assertEqual(shown, set(CAT.widgets))

    def test_extras_follow_the_widgets(self):
        ids = [m["id"] for m in CAT.modules_for({"youtube", "weather"})]
        self.assertEqual(ids, ["weather", "videos"])
        self.assertIn("speech", [m["id"] for m in CAT.modules_for(set(), voice=True)])
        self.assertNotIn("spotify-connect", [m["id"] for m in CAT.modules_for({"spotify"}, apt=False)])


class Layout(unittest.TestCase):
    def check(self, pages, widgets):
        for w in widgets:
            self.assertLessEqual(w["x"] + w["width"], plan.COLUMNS, w)
            self.assertLessEqual(w["y"] + w["height"], plan.ROWS, w)
            self.assertLess(w["page"], len(pages))
        for i, a in enumerate(widgets):
            for b in widgets[i + 1:]:
                if a["page"] != b["page"]:
                    continue
                apart = (a["x"] + a["width"] <= b["x"] or b["x"] + b["width"] <= a["x"]
                         or a["y"] + a["height"] <= b["y"] or b["y"] + b["height"] <= a["y"])
                self.assertTrue(apart, f"{a['type']} overlaps {b['type']}")

    def test_every_preset_lays_out_without_overlaps(self):
        for p in CAT.presets:
            for immich in (True, False):
                chosen = CAT.preset_widgets(p, immich)
                pages, widgets = plan.layout(CAT, chosen)
                self.assertEqual({w["type"] for w in widgets}, chosen)
                self.check(pages, widgets)

    def test_everything_at_once(self):
        pages, widgets = plan.layout(CAT, set(CAT.widgets))
        self.assertEqual(len(widgets), len(CAT.widgets))
        self.check(pages, widgets)
        self.assertEqual(len({w["id"] for w in widgets}), len(widgets))

    def test_nothing_is_no_pages(self):
        self.assertEqual(plan.layout(CAT, set()), ([], []))


IMMICH = {"immichUrl": "http://192.168.1.20:2283", "apiKey": "k"}


class WithoutImmich(unittest.TestCase):
    """Immich is optional: without one, the presets leave out what needs it."""

    def test_the_widgets_that_need_immich(self):
        for t in plan.NEEDS_IMMICH:
            self.assertIn(t, CAT.widgets)
            self.assertIn("Immich", CAT.widgets[t]["description"], t)
        # Any photo widget that talks about Immich is one of them; Updates and
        # Services watch Immich too, but work without it.
        photos = {t for t, w in CAT.widgets.items()
                  if w["category"] == "Photos, music & TV" and "Immich" in w["description"]}
        self.assertEqual(photos, plan.NEEDS_IMMICH)
        self.assertEqual(plan.NEEDS_IMMICH, {"immich", "immich_albums", "immich_library",
                                             "memories", "birthdays"})

    def test_presets_leave_them_out(self):
        for p in CAT.presets:
            self.assertEqual(CAT.preset_widgets(p, True), set(p["widgets"]))
            without = CAT.preset_widgets(p, False)
            self.assertFalse(without & plan.NEEDS_IMMICH, p["id"])
            self.assertEqual(without, set(p["widgets"]) - plan.NEEDS_IMMICH)

    def test_which_presets_change(self):
        lost = {p["id"]: set(p["widgets"]) - CAT.preset_widgets(p, False) for p in CAT.presets}
        self.assertEqual(lost, {
            "starter": {"immich"},
            "family": {"birthdays", "memories"},
            "smart-home": set(),
            "media": {"immich_library", "immich"},
            "home-lab": set(),
            "choose": set(),
        })

    def test_what_a_preset_says_it_holds_follows(self):
        for p in CAT.presets:
            self.assertEqual(CAT.preset_about(p, True), p["about"])
            if set(p["widgets"]) & plan.NEEDS_IMMICH:
                about = CAT.preset_about(p, False)
                self.assertNotEqual(about, p["about"], p["id"])
                for word in ("photo", "birthday"):
                    self.assertNotIn(word, about.lower(), p["id"])
            else:
                self.assertEqual(CAT.preset_about(p, False), p["about"])

    def test_the_count_is_what_is_laid_out(self):
        for p in CAT.presets:
            for immich in (True, False):
                chosen = CAT.preset_widgets(p, immich)
                pages, widgets = plan.layout(CAT, chosen)
                self.assertEqual(plan.summary(CAT, chosen), (len(chosen), len(pages)))
        starter = CAT.preset("starter")
        self.assertEqual(plan.summary(CAT, CAT.preset_widgets(starter, True))[0], 8)
        self.assertEqual(plan.summary(CAT, CAT.preset_widgets(starter, False))[0], 7)
        for p in CAT.presets:
            with_, without = (plan.summary(CAT, CAT.preset_widgets(p, i)) for i in (True, False))
            self.assertLessEqual(without[1], with_[1], p["id"])

    def test_the_photo_widgets_follow_immich_coming_and_going(self):
        starter = CAT.preset("starter")
        # Ticked by hand meanwhile: the radio in, the news out.
        mine = (CAT.preset_widgets(starter, False) | {"radio"}) - {"news"}
        back = plan.follow_immich(mine, starter, True)
        self.assertEqual(back, mine | {"immich"})
        self.assertEqual(plan.follow_immich(back, starter, False), mine)

    def test_configured(self):
        self.assertFalse(plan.immich_configured({}))
        self.assertFalse(plan.immich_configured({"immichUrl": ""}))
        self.assertFalse(plan.immich_configured({"immichUrl": "https://photos.example.com"}))
        self.assertTrue(plan.immich_configured(IMMICH))


class FakeUI:
    """Answers as told, or with each screen's default; keeps what it was shown."""

    def __init__(self):
        self.picks = []
        self.shown = []

    def choose(self, heading, intro, options, default=0, **_):
        self.shown.append(("choose", heading, options))
        return self.picks.pop(0) if self.picks else default

    def checklist(self, heading, intro, groups, detail=None, tags=None):
        self.shown.append(("checklist", groups, detail, tags or {}))
        return {key for _, items in groups for key, _, _, ticked in items if ticked}


def a_setup(config=None):
    with mock.patch.object(plan, "read_config", return_value=dict(config or {})), \
            mock.patch.object(plan, "installed", return_value=False):
        s = setup.Setup(FakeUI(), [])
    s.hostname = "homecanvas"
    return s


def preset_index(preset_id):
    return [p["id"] for p in CAT.presets].index(preset_id)


class TheSteps(unittest.TestCase):
    """The dashboard, widgets and review steps, with Immich and without."""

    def test_a_good_start_without_immich_has_no_photo(self):
        s = a_setup()
        s.stage_dashboard()
        self.assertEqual(s.widgets, set(CAT.preset("starter")["widgets"]) - {"immich"})
        about = dict(s.ui.shown[0][2])["A good start"]
        self.assertNotIn("photo", about)

    def test_with_immich_already_there_it_keeps_its_photo(self):
        s = a_setup(IMMICH)
        s.stage_dashboard()
        self.assertIn("immich", s.widgets)

    def test_with_immich_given_now_it_keeps_its_photo(self):
        s = a_setup()
        s.immich = ("http://192.168.1.20:2283", "k")
        s.stage_dashboard()
        self.assertIn("immich", s.widgets)

    def test_family_and_media_without_immich(self):
        for preset_id, gone in (("family", {"birthdays", "memories"}),
                                ("media", {"immich", "immich_library"})):
            s = a_setup()
            s.ui.picks = [preset_index(preset_id)]
            s.stage_dashboard()
            self.assertEqual(s.preset, preset_id)
            self.assertFalse(s.widgets & gone, preset_id)
            self.assertEqual(s.widgets, set(CAT.preset(preset_id)["widgets"]) - gone)

    def test_going_back_to_give_immich_brings_the_photos_back(self):
        s = a_setup()
        s.stage_dashboard()
        s.widgets = (s.widgets | {"radio"}) - {"news"}
        s.immich = ("http://192.168.1.20:2283", "k")  # back to Photos, and an answer
        s.stage_dashboard()
        self.assertIn("immich", s.widgets)
        self.assertIn("radio", s.widgets)
        self.assertNotIn("news", s.widgets)
        s.immich = None  # and back again, to skip it after all
        s.stage_dashboard()
        self.assertNotIn("immich", s.widgets)
        self.assertIn("radio", s.widgets)

    def test_the_checklist_marks_them_unticked(self):
        s = a_setup()
        s.stage_dashboard()
        s.stage_widgets()
        _, groups, detail, tags = s.ui.shown[-1]
        self.assertEqual(set(tags), plan.NEEDS_IMMICH)
        self.assertEqual(set(tags.values()), {"needs Immich"})
        listed = {key: ticked for _, items in groups for key, _, _, ticked in items}
        for t in plan.NEEDS_IMMICH:
            self.assertIn(t, listed)
            self.assertFalse(listed[t], t)
        self.assertTrue(detail("memories").startswith("Needs an Immich server"))
        self.assertFalse(detail("clock").startswith("Needs an Immich server"))

    def test_with_immich_the_checklist_marks_nothing(self):
        s = a_setup(IMMICH)
        s.stage_dashboard()
        s.stage_widgets()
        _, _, detail, tags = s.ui.shown[-1]
        self.assertEqual(tags, {})
        self.assertFalse(detail("memories").startswith("Needs an Immich server"))

    def test_the_review_counts_what_is_laid_out(self):
        for config, count in (({}, 7), (IMMICH, 8)):
            s = a_setup(config)
            s.stage_dashboard()
            n, pages = plan.summary(CAT, s.widgets)
            self.assertEqual(n, count)
            texts = [t for t, _ in s.plan_lines()]
            self.assertIn(f"Lay out {n} widgets on {pages} pages", texts)
            self.assertEqual(any(t.startswith("No Immich") for t in texts), not config)

    def test_the_review_says_when_a_photo_widget_will_wait(self):
        s = a_setup()
        s.stage_dashboard()
        s.widgets.add("memories")
        texts = [t for t, _ in s.plan_lines()]
        self.assertTrue(any(t.endswith("(1 empty until Immich is connected)") for t in texts), texts)


class Config(unittest.TestCase):
    def old(self):
        return {"dashboard": {"themeId": "glass", "pages": [{"name": "Mine"}],
                              "widgets": [{"id": "w7", "type": "clock", "page": 0}]},
                "apiKey": "secret"}

    def test_replace(self):
        c = plan.apply_dashboard(self.old(), CAT, {"weather", "news"}, "lcars", "replace")
        d = c["dashboard"]
        self.assertEqual(d["themeId"], "lcars")
        self.assertTrue(d["enabled"])
        self.assertEqual({w["type"] for w in d["widgets"]}, {"weather", "news"})
        self.assertEqual(c["apiKey"], "secret")

    def test_add_goes_on_new_pages_with_new_ids(self):
        d = plan.apply_dashboard(self.old(), CAT, {"weather"}, "lcars", "add")["dashboard"]
        self.assertEqual(d["widgets"][0]["id"], "w7")
        self.assertEqual(d["widgets"][1]["id"], "w8")
        self.assertEqual(d["widgets"][1]["page"], 1)
        self.assertEqual(d["pages"][0]["name"], "Mine")

    def test_keep_changes_only_the_theme(self):
        d = plan.apply_dashboard(self.old(), CAT, {"weather"}, "paper", "keep")["dashboard"]
        self.assertEqual(d["themeId"], "paper")
        self.assertEqual([w["type"] for w in d["widgets"]], ["clock"])

    def test_answers_land_where_the_app_reads_them(self):
        c = {"weather": {"location": "X", "latitude": 1.0, "resolvedLabel": "X"}}
        plan.apply_answers(c, "weather", {"location": " Colchester "})
        self.assertEqual(c["weather"], {"location": "Colchester", "enabled": True})
        plan.apply_answers(c, "home-assistant", {"url": "http://ha:8123/", "token": "t"})
        self.assertEqual(c["homeAssistant"], {"baseUrl": "http://ha:8123", "token": "t"})
        plan.apply_answers(c, "homey", {"address": "10.0.0.5", "key": "k"})
        self.assertEqual(c["homey"], {"address": "10.0.0.5", "apiKey": "k"})

    def test_voice(self):
        c = plan.apply_voice({}, {"phrase": "computer"})
        self.assertEqual(c["screen"], {"voiceControl": True, "wakeWord": {"phrase": "computer"}})

    def test_written_privately_with_the_old_one_kept(self):
        with tempfile.TemporaryDirectory() as d:
            path = os.path.join(d, "config.json")
            plan.write_config({"a": 1}, path)
            plan.write_config({"a": 2}, path)
            with open(path) as f:
                self.assertEqual(json.load(f), {"a": 2})
            self.assertEqual(os.stat(path).st_mode & 0o777, 0o600)
            kept = [f for f in os.listdir(d) if f.startswith("config.json.before-installer-")]
            self.assertEqual(len(kept), 1)

    def test_a_missing_or_broken_config_reads_as_empty(self):
        with tempfile.TemporaryDirectory() as d:
            self.assertEqual(plan.read_config(os.path.join(d, "none.json")), {})
            path = os.path.join(d, "bad.json")
            with open(path, "w") as f:
                f.write("{not json")
            self.assertEqual(plan.read_config(path), {})


class ThisMachine(unittest.TestCase):
    def test_microphones_from_wpctl(self):
        self.assertEqual(plan.microphones(WPCTL), [
            ("48", "Buildwin Media-Player Mono", False),
            ("87", "Webcam C270 Analog Stereo", True),
        ])

    def test_no_pipewire_is_no_microphones(self):
        self.assertEqual(plan.microphones(""), [])


class Colours(unittest.TestCase):
    def test_blend(self):
        self.assertEqual(setup.blend("#ffff9900", "#000000"), "#ff9900")
        self.assertEqual(setup.blend("#0b0c10", "#ffffff"), "#0b0c10")
        self.assertEqual(setup.blend("#80ffffff", "#000000"), "#808080")



class ImmichKey(unittest.TestCase):
    def test_a_key_that_cant_go_in_a_header_is_turned_down_not_a_crash(self):
        # A key pasted with a curly quote, or with a line break, can't be sent
        # as a header at all: the installer says so instead of stopping.
        for bad in (
            UnicodeEncodeError("latin-1", "\u201ckey", 0, 1, "ordinal not in range"),
            ValueError("Invalid header value"),
        ):
            with mock.patch.object(plan, "_get", side_effect=[(200, b'{"res":"pong"}'), bad]):
                ok, msg, _ = plan.check_immich("https://photos.example.com", "\u201ckey\u201d")
            self.assertFalse(ok)
            self.assertTrue(msg.startswith("Couldn't ask Immich"), msg)

if __name__ == "__main__":
    unittest.main()

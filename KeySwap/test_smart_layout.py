import unittest

from smart_layout import convert_en_to_th, smart_convert
from windows_runtime import LeftChord


class SmartLayoutTests(unittest.TestCase):
    def test_reverse_and_existing_thai(self):
        for word in ("hello", "world", "commit", "deploy", "msg", "support"):
            self.assertEqual(smart_convert(convert_en_to_th(word)), word)
        self.assertEqual(smart_convert("สวัสดีครับ ผมแก้แล้ว หน่อย"), "สวัสดีครับ ผมแก้แล้ว หน่อย")

    def test_modifier_chord_once_and_both_orders(self):
        for first, second in ((0xA0, 0xA4), (0xA4, 0xA0)):
            chord = LeftChord()
            events = [(first, True), (second, True), (second, True),
                      (first, False), (second, False)]
            outcomes = [chord.feed(*event) for event in events]
            self.assertEqual(sum(trigger for _, trigger in outcomes), 1)
            self.assertEqual(outcomes[-1], (False, True))

    def test_intellij_ctrl_alt_shift_shortcuts_pass_through(self):
        for prefix in ([(0xA2, True), (0xA4, True), (0xA0, True)],
                       [(0xA4, True), (0xA0, True), (0xA2, True)]):
            for key in (0x46, 0x4B):  # F: fetch, K: pull
                chord = LeftChord()
                events = prefix + [(key, True), (key, False),
                                   (0xA0, False), (0xA4, False), (0xA2, False)]
                outcomes = [chord.feed(*event) for event in events]
                self.assertFalse(any(swallow or trigger for swallow, trigger in outcomes))

    def test_other_shortcut_does_not_switch(self):
        chord = LeftChord()
        events = [(0xA4, True), (0xA0, True), (0x41, True),
                  (0x41, False), (0xA0, False), (0xA4, False)]
        self.assertFalse(any(chord.feed(*event)[1] for event in events))

    def test_known_mapping(self):
        self.assertEqual(convert_en_to_th("l;ylfu8iy["), "สวัสดีครับ")

    def test_mixed_message(self):
        self.assertEqual(
            smart_convert("ผมแก้ bug แล้วนะ l;ylfu8iy["),
            "ผมแก้ bug แล้วนะ สวัสดีครับ",
        )

    def test_short_pronounceable_wrong_layout_word(self):
        self.assertEqual(smart_convert("ขอ commit msg sojvp"), "ขอ commit msg หน่อย")

    def test_english_is_preserved(self):
        cases = (
            "hello world",
            "spring boot endpoint deploy production",
            "API error config",
            "git commit",
        )
        for text in cases:
            with self.subTest(text=text):
                self.assertEqual(smart_convert(text), text)

    def test_structured_text_is_preserved(self):
        cases = (
            "https://example.com/api",
            "name@example.com",
            r"C:\Users\Test",
            "/mnt/data/file.txt",
            "getUserById",
            "snake_case",
            "CRMLD-1234",
            "v1.2.3",
            "Java17",
        )
        for text in cases:
            with self.subTest(text=text):
                self.assertEqual(smart_convert(text), text)

    def test_whitespace_is_exact(self):
        source = "ผม\tbug  l;ylfu8iy[\n🙂"
        self.assertEqual(smart_convert(source), "ผม\tbug  สวัสดีครับ\n🙂")


if __name__ == "__main__":
    unittest.main()

"""Tests of the card that prepares a project. Run with `make test_mac`."""

import pathlib
import tempfile
import unittest

import project


class ProjectTest(unittest.TestCase):
    def setUp(self):
        place = tempfile.TemporaryDirectory()
        self.addCleanup(place.cleanup)
        self.folder = pathlib.Path(place.name)

    def write_card(self, text):
        card = self.folder / project.CARD
        card.parent.mkdir()
        card.write_text(text)

    def test_project_without_a_card_is_not_prepared(self):
        self.assertEqual(project.read_card(self.folder), "")

    def test_empty_card_does_not_count(self):
        self.write_card("\n")
        self.assertEqual(project.read_card(self.folder), "")

    def test_card_is_read_but_not_without_end(self):
        self.write_card("# ipad-client\n" + "x" * project.MAX_CARD)
        text = project.read_card(self.folder)
        self.assertTrue(text.startswith("# ipad-client"))
        self.assertEqual(len(text), project.MAX_CARD)

    def test_brief_names_the_project_and_the_card(self):
        brief = project.brief(self.folder)
        self.assertIn(str(self.folder / project.CARD), brief)
        self.assertNotIn("{project}", brief)
        self.assertNotIn("{card}", brief)

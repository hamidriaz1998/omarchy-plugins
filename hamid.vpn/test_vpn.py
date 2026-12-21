import unittest
from unittest.mock import patch
from pathlib import Path
import vpn


class VpnTests(unittest.TestCase):
    idle = {"n":"disconnected","m":"disconnected"}

    def test_city_parser(self):
        import catalog
        self.assertEqual(catalog.parse("Available cities/states (2) in US\nnew_york   california\n"),
                         ["california", "new_york"])
        for value in ("<img>", "--help", "a;id", "x"*97):
            with self.assertRaises(vpn.Failure):
                catalog.parse("Available cities/states (1)\n" + value)

    @patch("catalog.cached")
    @patch("vpn.privileged")
    @patch("vpn.checked")
    def test_city_connect(self, checked, privileged, cached):
        cached.side_effect = lambda mode: {"US": ["New_York" if mode == "n" else "new_york"]}
        vpn.action("connect", "n", "US", "hosting", self.idle, {}, "New_York")
        checked.assert_called_once_with([vpn.NORD, "connect", "US", "New_York"])
        vpn.action("connect", "m", "US", "hosting", self.idle, {}, "new_york")
        self.assertEqual(privileged.call_args.args[0][-1], "--city=new_york")
        for country, city in [("DE", "new_york"), ("US", "New_York"), ("US", "--help")]:
            with self.assertRaises(vpn.Failure):
                vpn.action("connect", "m", country, "hosting", self.idle, {}, city)

    def test_two_columns(self):
        self.assertEqual(vpn.locations("m", "CODE COUNTRY   CODE COUNTRY\nDE Germany    GB United Kingdom\nCA Canada"), ["CA","DE","GB"])
        self.assertEqual(vpn.locations("n", "United_States\tGermany\nUnited_Kingdom"), ["DE","GB","US"])

    def test_fields(self):
        self.assertEqual(vpn.field("Country:\tDE (Germany)", "Country"), "DE (Germany)")
        self.assertEqual(vpn.field("City: <img src='https://example.com'>", "City"), "")
        self.assertEqual(vpn.field("City: " + "A"*80, "City"), "")
        self.assertEqual(vpn.nord_status(0, "Status: Connected\nCity: Berlin"), "connected")
        self.assertEqual(vpn.nord_status(1, "Permission denied"), "access")
        self.assertEqual(vpn.nord_status(1, "missing nordvpnd.sock"), "stopped")

    def test_plain_text(self):
        qml = Path(__file__).with_name("BarWidget.qml").read_text()
        self.assertIn('tooltipText: l.t("title")', qml)
        self.assertIn("textFormat: Text.PlainText", qml)
        self.assertEqual(qml.count(": Text {"), 1)

    @patch("vpn.privileged")
    @patch("vpn.checked")
    def test_connect(self, checked, privileged):
        vpn.action("connect", "n", "", "hosting", self.idle, {})
        checked.assert_called_once_with([vpn.NORD,"connect"])
        vpn.action("connect", "m", "DE", "hosting", self.idle, {})
        self.assertEqual(privileged.call_args.args[0], [vpn.MYST,"connect","--ip-type","hosting","--country","DE","--city="])
        for country in ("DE; id", "--help", "<img>"):
            with self.assertRaises(vpn.Failure):
                vpn.action("connect", "m", country, "hosting", self.idle, {})
        for n, m, p in [("connected","disconnected","m"),("disconnected","interface","n"),("unknown","disconnected","m")]:
            with self.assertRaises(vpn.Failure):
                vpn.action("connect", p, "DE", "hosting", {"n":n,"m":m}, {})
        self.assertEqual(privileged.call_count,1)
        self.assertEqual(checked.call_count,1)

    @patch("vpn.privileged")
    def test_disconnect(self, privileged):
        vpn.action("disconnect", "m", "", "hosting", {"m":"interface"}, {})
        self.assertEqual(privileged.call_args.args[0], [vpn.MYST,"disconnect"])
        with self.assertRaises(vpn.Failure):
            vpn.action("disconnect", "m", "", "hosting", self.idle, {})


if __name__ == "__main__":
    unittest.main()

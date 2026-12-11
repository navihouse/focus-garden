"""Exercise Edge profile reuse and CSRF rotation with a synthetic loopback site."""
import importlib.util
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sys
import tempfile
import threading
import unittest
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit

spec = importlib.util.spec_from_file_location("edge_scraper", Path(__file__).resolve().parents[1] / "assets/study_scraper.py")
scraper = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = scraper
spec.loader.exec_module(scraper)


class EdgeTests(unittest.TestCase):
    def test_first_use_requests_login(self):
        with tempfile.TemporaryDirectory() as profile:
            _, report = scraper.collect_icourse_edge(profile, None, None)
            self.assertEqual(report.warnings, ["edge_login"])

    @unittest.skipUnless(sys.platform == "win32" and importlib.util.find_spec("playwright"), "requires Windows, Edge and Playwright")
    def test_browser_restarts_and_platform_rotates_token(self):
        from playwright.sync_api import sync_playwright

        class Site(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_GET(self):
                self.send_response(200)
                if self.path == "/login":
                    self.send_header("Set-Cookie", "session=fixture; Path=/; HttpOnly; Max-Age=3600")
                    self.send_header("Set-Cookie", "NTESSTUDYSI=first; Path=/; Max-Age=3600")
                self.end_headers()

            def do_POST(self):
                token = parse_qs(urlsplit(self.path).query)["csrfKey"][0]
                cookies = self.headers.get("Cookie", "").split("; ")
                if (self.server.revoked or self.headers.get("edu-script-token") != token or
                        "NTESSTUDYSI=" + token not in cookies or "session=fixture" not in cookies):
                    self.send_error(401)
                    return
                self.server.tokens.append(token)
                body = parse_qs(self.rfile.read(int(self.headers["Content-Length"])).decode())
                self.send_response(200)
                self.send_header("Set-Cookie", f"NTESSTUDYSI=next{len(self.server.tokens)}; Path=/; Max-Age=3600")
                self.end_headers()
                if "termId" in body:
                    result = {"exams": [{"id": 5, "name": "合成考试"}]}
                else:
                    result = {"result": [{"id": 1, "termPanel": {"id": 2}}] if body["courseType"] == ["1"] else []}
                self.wfile.write(json.dumps({"code": 0, "result": result}).encode())

        with tempfile.TemporaryDirectory() as profile, ThreadingHTTPServer(("127.0.0.1", 0), Site) as site:
            site.tokens, site.revoked = [], False
            threading.Thread(target=site.serve_forever, daemon=True).start()
            origin = f"http://127.0.0.1:{site.server_port}"
            try:
                with sync_playwright() as driver:
                    context = driver.chromium.launch_persistent_context(profile, channel="msedge", chromium_sandbox=True)
                    context.new_page().goto(origin + "/login")
                    context.close()
                with patch.multiple(scraper, IC_ORIGIN=origin, IC_PANEL_URL=origin + "/panel", IC_TERM_URL=origin + "/term"):
                    def run():
                        return scraper.collect_icourse_edge(profile, scraper.build_parser().parse_args([]), lambda _: None)
                    for _ in range(2):
                        items, report = run()
                        self.assertTrue(report.ok, report.warnings)
                        self.assertEqual([item.title for item in items], ["合成考试"])
                    self.assertEqual(site.tokens, ["first", "next1", "next2", "next3", "next4", "next5"])
                    site.revoked = True
                    self.assertEqual(run()[1].warnings, ["edge_login"])
            finally:
                site.shutdown()


if __name__ == "__main__":
    unittest.main()

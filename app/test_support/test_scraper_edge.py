"""Exercise Edge profile reuse and CSRF rotation with a synthetic loopback site."""
import importlib.util
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sys
import tempfile
import threading
import unittest
from unittest.mock import Mock, patch
from urllib.parse import parse_qs, urlsplit

spec = importlib.util.spec_from_file_location("edge_scraper", Path(__file__).resolve().parents[1] / "assets/study_scraper.py")
scraper = importlib.util.module_from_spec(spec)
sys.modules[spec.name] = scraper
spec.loader.exec_module(scraper)


class EdgeTests(unittest.TestCase):
    def test_first_use_requests_login(self):
        with tempfile.TemporaryDirectory() as profile:
            for collect in (scraper.collect_icourse_edge, scraper.collect_chaoxing_edge):
                _, report = collect(profile, None, None)
                self.assertEqual(report.warnings, ["edge_login"])

    def test_dual_browser_mode_does_not_read_cookie_files(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(scraper, "load_cookies") as load:
            result = scraper.main(["--quiet", "--out-dir", folder,
                                   "--chaoxing-edge-profile", str(Path(folder, "cx")),
                                   "--icourse-edge-profile", str(Path(folder, "mooc"))])
            self.assertEqual(result, 0)
            load.assert_not_called()
            data = json.loads(Path(folder, "todos.json").read_text(encoding="utf-8"))
            self.assertEqual([(r["platform"], r["ok"], r["warnings"]) for r in data["sources"]],
                             [("chaoxing", False, ["edge_login"]), ("icourse163", False, ["edge_login"])])

    def test_cx_rejects_external_addresses_and_does_not_follow_redirects(self):
        context = Mock()
        http = scraper._ChaoxingEdgeHttp(context, 20)
        for url in ("http://mooc1.chaoxing.com", "https://example.invalid", scraper.IC_PANEL_URL):
            with self.assertRaises(scraper.HttpError):
                http.get(url, referer=scraper.CX_COURSE_PAGE)
        context.request.get.assert_not_called()
        for status in (302, 401, 403, 200):
            response = Mock(status=status)
            response.body.return_value = "请先登录".encode()
            context.request.get.return_value = response
            with self.assertRaises(scraper.AuthExpired):
                http.get(scraper.CX_TASK_LIST_URLS["work"], referer=scraper.CX_COURSE_PAGE)
            self.assertEqual(context.request.get.call_args.kwargs["max_redirects"], 0)
            response.dispose.assert_called_once()

    def test_course_list_fallback_without_changing_the_login(self):
        context = Mock()
        missing = Mock(status=404)
        missing.body.return_value = b""
        alternate = Mock(status=200)
        alternate.body.return_value = b'[{"courseId":55,"classId":3,"name":"example"}]'
        context.request.get.side_effect = [missing, alternate]
        courses, _ = scraper.cx_discover_courses(scraper._ChaoxingEdgeHttp(context, 20), lambda _: None)
        self.assertEqual([course.title for course in courses], ["example"])
        self.assertEqual(context.request.get.call_count, 2)
        missing.dispose.assert_called_once()
        alternate.dispose.assert_called_once()

    def test_mixed_mode_does_not_require_the_other_login_to_work(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(
                scraper, "collect_chaoxing_edge", return_value=([], scraper.SourceReport("chaoxing", courses=1))):
            result = scraper.main(["--quiet", "--out-dir", folder,
                                   "--chaoxing-edge-profile", str(Path(folder, "cx")),
                                   "--icourse163-cookie", str(Path(folder, "missing.txt"))])
            self.assertEqual(result, 0)
            data = json.loads(Path(folder, "todos.json").read_text(encoding="utf-8"))
            self.assertEqual([(r["platform"], r["ok"]) for r in data["sources"]],
                             [("chaoxing", True), ("icourse163", False)])

    @unittest.skipUnless(sys.platform == "win32" and importlib.util.find_spec("playwright"), "requires Windows, Edge and Playwright")
    def test_chaoxing_reuses_its_own_login_and_stops_on_expiry(self):
        from playwright.sync_api import sync_playwright

        class Site(BaseHTTPRequestHandler):
            def log_message(self, *args):
                pass

            def do_GET(self):
                path = urlsplit(self.path).path
                if path == "/login":
                    self.send_response(200)
                    self.send_header("Set-Cookie", "fixture=ok; Path=/; HttpOnly; Max-Age=3600")
                    self.end_headers()
                    return
                if "fixture=ok" not in self.headers.get("Cookie", ""):
                    self.send_error(401)
                    return
                self.send_response(200)
                self.end_headers()
                if path == "/courses":
                    self.wfile.write(json.dumps([{"courseId": 11, "classId": 12, "name": "合成课程"}]).encode())
                elif path == "/work":
                    self.wfile.write(("请先登录" if self.server.revoked else
                                      '<li data="/work?workId=42"><p>合成作业</p>待完成</li>').encode())
                elif path == "/detail":
                    self.wfile.write("截止时间：2099-12-30 12:00".encode())

        with tempfile.TemporaryDirectory() as profile, ThreadingHTTPServer(("127.0.0.1", 0), Site) as site:
            site.revoked = False
            threading.Thread(target=site.serve_forever, daemon=True).start()
            origin = f"http://127.0.0.1:{site.server_port}"
            try:
                with sync_playwright() as driver:
                    context = driver.chromium.launch_persistent_context(profile, channel="msedge", chromium_sandbox=True)
                    context.new_page().goto(origin + "/login")
                    context.close()
                with patch.multiple(scraper, CX_COURSE_PAGE=origin + "/",
                                    CX_COURSE_LIST_URLS=(("fixture", origin + "/courses"),),
                                    CX_TASK_LIST_URLS={"work": origin + "/work", "exam": origin + "/exam"},
                                    CX_DETAIL_URLS={"work": origin + "/detail", "exam": origin + "/detail"}):
                    def run():
                        return scraper.collect_chaoxing_edge(profile, scraper.build_parser().parse_args([]), lambda _: None)
                    for _ in range(2):
                        items, report = run()
                        self.assertTrue(report.ok, report.warnings)
                        self.assertEqual([item.title for item in items], ["合成作业"])
                        self.assertEqual(items[0].due.year, 2099)
                    site.revoked = True
                    self.assertEqual(run()[1].warnings, ["edge_login"])
            finally:
                site.shutdown()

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

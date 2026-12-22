import importlib.util
import io
import os
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch


SCRIPT = Path(__file__).with_name("reconcile-domains.py")
SPEC = importlib.util.spec_from_file_location("reconcile_domains", SCRIPT)
reconcile_domains = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(reconcile_domains)


class ReconcileDomainsTest(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        (self.root / "terraform").mkdir()
        self.dns = self.root / "terraform/dns.yaml"
        self.routes = self.root / "terraform/routes.yaml"
        self.dns.write_text(
            "- zone: old.example\n"
            "  type: Forwarder\n"
            "  forwarder: 192.0.2.1\n"
            "- zone: keep.example\n"
            "  type: Forwarder\n"
            "  forwarder: 192.0.2.2\n"
            "  protocol: Tcp\n"
        )
        self.routes.write_text(
            "traffic_routes:\n"
            "  streaming:\n"
            '    description: "keep me"\n'
            "    source_networks:\n"
            "      - trusted\n"
            "      - iot-untrusted\n"
            "    destination:\n"
            "      domain:\n"
            '        - "old.example"\n'
            '        - "keep.example"\n'
            "  unrelated:\n"
            "    enabled: false\n"
        )
        self.config = {"sources": {"streaming": {
            "url": "https://example.com/domains.txt",
            "dns_file": "terraform/dns.yaml",
            "forwarder": "192.0.2.3",
            "route_file": "terraform/routes.yaml",
            "route": "streaming",
        }}}

    def test_updates_both_targets_preserving_existing_zone_settings_and_other_routes(self):
        results = reconcile_domains.reconcile(
            self.root, self.config, lambda _: ["keep.example", "new.example"]
        )
        self.assertEqual(results[0]["dns_added"], ["new.example"])
        self.assertEqual(results[0]["dns_removed"], ["old.example"])
        self.assertEqual(results[0]["route_added"], ["new.example"])
        self.assertEqual(results[0]["route_removed"], ["old.example"])
        summary = reconcile_domains.render_summary(results)
        self.assertIn("Source domains: 2", summary)
        self.assertIn("DNS zones <code>terraform/dns.yaml</code>: updated (1 added, 1 removed)", summary)
        self.assertIn("Added: <code>new.example</code>", summary)
        self.assertIn("Removed: <code>old.example</code>", summary)
        yaml = reconcile_domains.yaml_handler()
        zones = yaml.load(self.dns.read_text())
        routes = yaml.load(self.routes.read_text())
        self.assertEqual(zones, [
            {"zone": "keep.example", "type": "Forwarder", "forwarder": "192.0.2.2", "protocol": "Tcp"},
            {"zone": "new.example", "type": "Forwarder", "forwarder": "192.0.2.3"},
        ])
        self.assertEqual(routes["traffic_routes"]["streaming"]["destination"]["domain"],
                         ["keep.example", "new.example"])
        self.assertEqual(routes["traffic_routes"]["streaming"]["source_networks"],
                         ["trusted", "iot-untrusted"])
        self.assertEqual(routes["traffic_routes"]["unrelated"], {"enabled": False})
        self.assertIn('description: "keep me"', self.routes.read_text())
        first_dns, first_routes = self.dns.read_bytes(), self.routes.read_bytes()
        results = reconcile_domains.reconcile(
            self.root, self.config, lambda _: ["keep.example", "new.example"]
        )
        self.assertEqual((self.dns.read_bytes(), self.routes.read_bytes()), (first_dns, first_routes))
        self.assertIn("unchanged (0 added, 0 removed)", reconcile_domains.render_summary(results))

    def test_summary_handles_different_targets_and_truncates_long_lists(self):
        self.routes.write_text(self.routes.read_text().replace("old.example", "route-only.example"))
        domains = [f"name{i:02}.example" for i in range(25)]
        results = reconcile_domains.reconcile(self.root, self.config, lambda _: domains)
        summary = reconcile_domains.render_summary(results)
        self.assertIn("updated (25 added, 2 removed)", summary)
        self.assertIn("<code>name19.example</code> and 5 more", summary)
        self.assertNotIn("<code>name20.example</code>", summary)
        self.assertIn("Removed: <code>keep.example</code>, <code>old.example</code>", summary)
        self.assertIn("Removed: <code>keep.example</code>, <code>route-only.example</code>", summary)

    def test_additional_domains_are_validated_and_persisted_in_both_targets(self):
        source = self.config["sources"]["streaming"]
        source["additional_domains"] = [" EXTRA.example ", "keep.example"]
        fetch = lambda _: ["keep.example", "new.example"]
        reconcile_domains.reconcile(self.root, self.config, fetch)
        yaml = reconcile_domains.yaml_handler()
        expected = ["extra.example", "keep.example", "new.example"]
        self.assertEqual([zone["zone"] for zone in yaml.load(self.dns.read_text())], expected)
        self.assertEqual(yaml.load(self.routes.read_text())["traffic_routes"]["streaming"]
                         ["destination"]["domain"], expected)
        before = self.dns.read_bytes(), self.routes.read_bytes()
        reconcile_domains.reconcile(self.root, self.config, fetch)
        self.assertEqual((self.dns.read_bytes(), self.routes.read_bytes()), before)
        for invalid in ("extra.example", [None], ["*.example.com"], ["a.example\nb.example"]):
            with self.subTest(invalid=invalid):
                source["additional_domains"] = invalid
                with self.assertRaises(ValueError):
                    reconcile_domains.reconcile(self.root, self.config, fetch)
                self.assertEqual((self.dns.read_bytes(), self.routes.read_bytes()), before)

    def test_main_writes_reconciliation_report_to_step_summary(self):
        config_path = self.root / "config.yaml"
        with config_path.open("w") as file:
            reconcile_domains.yaml_handler().dump(self.config, file)
        summary_path = self.root / "summary"
        reconcile = reconcile_domains.reconcile
        with patch.object(reconcile_domains, "ROOT", self.root), \
                patch.object(reconcile_domains, "CONFIG", config_path), \
                patch.object(reconcile_domains, "reconcile",
                             side_effect=lambda root, config: reconcile(root, config, lambda _: ["new.example"])), \
                patch.dict(os.environ, {"GITHUB_STEP_SUMMARY": str(summary_path)}):
            self.assertEqual(reconcile_domains.main(), 0)
        summary = summary_path.read_text()
        self.assertIn("## Domain reconciliation", summary)
        self.assertIn("Source domains: 1", summary)
        self.assertIn("DNS zones <code>terraform/dns.yaml</code>: updated (1 added, 2 removed)", summary)
        self.assertIn("UniFi route <code>terraform/routes.yaml:streaming</code>", summary)

    def test_workflow_reports_pull_request_and_failure_outcomes(self):
        workflow = reconcile_domains.yaml_handler().load(
            (SCRIPT.parents[1] / "workflows/reconcile-domains.yaml").read_text()
        )
        step = next(step for step in workflow["jobs"]["reconcile"]["steps"]
                    if step.get("name") == "Summarize workflow outcome")
        for reconcile_status, pr_status, operation, expected in (
            ("success", "success", "created", "Pull request created: [#42](https://example.com/pr/42)"),
            ("success", "success", "updated", "Pull request updated: [#42](https://example.com/pr/42)"),
            ("success", "success", "closed", "The no-longer-needed pull request was closed."),
            ("success", "success", "none", "No pull request was created or updated."),
            ("success", "failure", "", "Pull request creation or update failed."),
            ("failure", "skipped", "", "Reconciliation failed."),
            ("skipped", "skipped", "", "Reconciliation did not complete."),
        ):
            with self.subTest(reconcile_status=reconcile_status, pr_status=pr_status, operation=operation):
                summary_path = self.root / "outcome"
                summary_path.write_text("")
                environment = {
                    **os.environ, "GITHUB_STEP_SUMMARY": str(summary_path),
                    "RECONCILE_OUTCOME": reconcile_status, "PR_OUTCOME": pr_status,
                    "PR_OPERATION": operation, "PR_NUMBER": "42", "PR_URL": "https://example.com/pr/42",
                }
                subprocess.run(["bash", "-e", "-c", step["run"]], env=environment, check=True)
                self.assertIn(expected, summary_path.read_text())

    def test_invalid_later_source_does_not_write_earlier_changes(self):
        self.config["sources"]["invalid"] = {
            **self.config["sources"]["streaming"], "dns_file": "terraform/missing.yaml"
        }
        before = self.dns.read_bytes(), self.routes.read_bytes()
        with self.assertRaisesRegex(ValueError, "does not exist"):
            reconcile_domains.reconcile(self.root, self.config, lambda _: ["new.example"])
        self.assertEqual((self.dns.read_bytes(), self.routes.read_bytes()), before)

    def test_shared_routes_file_supports_multiple_mappings(self):
        self.routes.write_text(
            self.routes.read_text() + "  other:\n    destination:\n      domain:\n        - old.example\n"
        )
        second_dns = self.root / "terraform/other.yaml"
        second_dns.write_text(self.dns.read_text())
        self.config["sources"]["other"] = {
            **self.config["sources"]["streaming"], "dns_file": "terraform/other.yaml",
            "route": "other", "url": "https://example.com/other.txt",
        }
        reconcile_domains.reconcile(
            self.root, self.config,
            lambda url: ["other.example"] if url.endswith("other.txt") else ["new.example"],
        )
        routes = reconcile_domains.yaml_handler().load(self.routes.read_text())["traffic_routes"]
        self.assertEqual(routes["streaming"]["destination"]["domain"], ["new.example"])
        self.assertEqual(routes["other"]["destination"]["domain"], ["other.example"])

    def test_duplicate_targets_and_missing_routes_are_rejected_without_writes(self):
        before = self.dns.read_bytes(), self.routes.read_bytes()
        self.config["sources"]["second"] = dict(self.config["sources"]["streaming"])
        with self.assertRaisesRegex(ValueError, "duplicate target"):
            reconcile_domains.reconcile(self.root, self.config, lambda _: ["new.example"])
        del self.config["sources"]["second"]
        self.config["sources"]["streaming"]["route"] = "missing"
        with self.assertRaisesRegex(ValueError, "no destination.domain"):
            reconcile_domains.reconcile(self.root, self.config, lambda _: ["new.example"])
        self.assertEqual((self.dns.read_bytes(), self.routes.read_bytes()), before)

    def test_rejects_non_forwarder_entries_and_path_escape(self):
        self.dns.write_text("- zone: example.com\n  type: Primary\n")
        with self.assertRaisesRegex(ValueError, "forwarder zone"):
            reconcile_domains.reconcile(self.root, self.config, lambda _: ["new.example"])
        self.config["sources"]["streaming"]["dns_file"] = "../outside.yaml"
        with self.assertRaisesRegex(ValueError, "under terraform"):
            reconcile_domains.reconcile(self.root, self.config, lambda _: ["new.example"])

    def test_source_domain_validation(self):
        self.assertEqual(
            reconcile_domains.domains_from_text("# comment\n B.EXAMPLE \na.example\nb.example\n"),
            ["a.example", "b.example"],
        )
        for text in ("", "# only comment", "127.0.0.1", "*.example.com",
                     "example.com/path", "-bad.example", "example.com # comment"):
            with self.subTest(text=text), self.assertRaises(ValueError):
                reconcile_domains.domains_from_text(text)

    def test_fetch_rejects_bad_urls_redirects_and_oversized_sources(self):
        with self.assertRaisesRegex(ValueError, "HTTPS URL"):
            reconcile_domains.fetch_domains("http://example.com")

        class Response(io.BytesIO):
            def geturl(self):
                return "https://example.com/list"

        with patch.object(reconcile_domains, "urlopen", return_value=Response(b"a" * (1024 * 1024 + 1))):
            with self.assertRaisesRegex(ValueError, "1 MiB"):
                reconcile_domains.fetch_domains("https://example.com")

        class InsecureResponse(Response):
            def geturl(self):
                return "http://example.com/list"

        with patch.object(reconcile_domains, "urlopen", return_value=InsecureResponse(b"example.com")):
            with self.assertRaisesRegex(ValueError, "non-HTTPS"):
                reconcile_domains.fetch_domains("https://example.com")


if __name__ == "__main__":
    unittest.main()

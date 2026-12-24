import base64, json, os, shutil, subprocess, sys, tempfile, unittest
sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
import next_version as nv

PROJECT = """
		A1 /* Release */ = {
			buildSettings = {
				CURRENT_PROJECT_VERSION = 1;
				MARKETING_VERSION = 1.0.3;
				PRODUCT_BUNDLE_IDENTIFIER = com.example.app;
			};
		};
		A2 /* Release */ = {
			buildSettings = {
				MARKETING_VERSION = "1.0.3";
				PRODUCT_BUNDLE_IDENTIFIER = com.example.app.share;
			};
		};
"""


class NextVersionTests(unittest.TestCase):
    def test_open_version_is_kept(self):
        self.assertEqual(nv.next_version("1.0.3", [("1.0.2", "READY_FOR_SALE"), ("1.0.3", "PREPARE_FOR_SUBMISSION")]), "1.0.3")
        self.assertEqual(nv.next_version("1.0.3", [("1.0.3", "WAITING_FOR_REVIEW")]), "1.0.3")
        self.assertEqual(nv.next_version("1.0.3", [("1.0.3", "IN_REVIEW")]), "1.0.3")
        self.assertEqual(nv.next_version("1.0.3", [("1.0.3", "REJECTED")]), "1.0.3")
        self.assertEqual(nv.next_version("1.0.3", []), "1.0.3")

    def test_approved_version_moves_to_next_patch(self):
        self.assertEqual(nv.next_version("1.0.2", [("1.0.2", "READY_FOR_DISTRIBUTION")]), "1.0.3")
        self.assertEqual(nv.next_version("1.0.2", [("1.0.2", "PENDING_DEVELOPER_RELEASE")]), "1.0.3")
        self.assertEqual(nv.next_version("1.0.2", [("1.0.2", "ACCEPTED")]), "1.0.3")

    def test_goes_above_the_newest_closed_version(self):
        self.assertEqual(nv.next_version("1.0.2", [("1.0.2", "REPLACED_WITH_NEW_VERSION"), ("1.0.5", "READY_FOR_SALE")]), "1.0.6")

    def test_a_higher_version_in_the_repo_is_kept(self):
        self.assertEqual(nv.next_version("1.1.0", [("1.0.9", "READY_FOR_SALE")]), "1.1.0")
        self.assertEqual(nv.next_version("2.0", [("1.9.9", "READY_FOR_SALE")]), "2.0")

    def test_short_versions_compare_as_patch_zero(self):
        self.assertEqual(nv.next_version("1.1", [("1.1.0", "READY_FOR_SALE")]), "1.1.1")
        self.assertEqual(nv.next_version("1.0.3", [("1.1", "READY_FOR_SALE")]), "1.1.1")

    def test_odd_values_change_nothing(self):
        self.assertEqual(nv.next_version("beta", [("1.0.0", "READY_FOR_SALE")]), "beta")
        self.assertEqual(nv.next_version("1.0.3", [("junk", "READY_FOR_SALE")]), "1.0.3")

    def test_rewrite_sets_every_target(self):
        out = nv.rewrite(PROJECT, "1.0.4")
        self.assertEqual(out.count("MARKETING_VERSION = 1.0.4;"), 2)
        self.assertIn("CURRENT_PROJECT_VERSION = 1;", out)
        self.assertEqual(nv.current_version(out), "1.0.4")
        self.assertEqual(out.replace("1.0.4", "1.0.3").replace('= 1.0.3;\n\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.example.app.share', '= "1.0.3";\n\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = com.example.app.share'), PROJECT)

    def test_current_version_is_the_highest(self):
        self.assertEqual(nv.current_version(PROJECT), "1.0.3")
        self.assertEqual(nv.current_version(PROJECT.replace("MARKETING_VERSION = 1.0.3;", "MARKETING_VERSION = 1.0;", 1)), "1.0.3")
        self.assertIsNone(nv.current_version(PROJECT.replace("MARKETING_VERSION = 1.0.3;", "MARKETING_VERSION = beta;", 1)))
        self.assertIsNone(nv.current_version("nothing here"))

    def test_bundle_id_prefers_xcode_cloud_then_shortest(self):
        os.environ.pop("CI_BUNDLE_ID", None)
        self.assertEqual(nv.bundle_id(PROJECT), "com.example.app")
        os.environ["CI_BUNDLE_ID"] = "com.example.other"
        self.assertEqual(nv.bundle_id(PROJECT), "com.example.other")
        os.environ.pop("CI_BUNDLE_ID")

    def _run_with(self, asc=None, lookup=None):
        """main() on a temp project, with Apple's answers faked."""
        with tempfile.NamedTemporaryFile("w", suffix=".pbxproj", delete=False) as f:
            f.write(PROJECT)
        calls = []
        def fake_get(url, jwt=None):
            calls.append(url)
            if "itunes.apple.com" in url:
                if lookup is None: raise RuntimeError("offline")
                return lookup
            return asc(url)
        old = nv.get_json; nv.get_json = fake_get
        try:
            self.assertEqual(nv.main(f.name), 0)
        finally:
            nv.get_json = old
        with open(f.name) as g:
            out = g.read()
        os.unlink(f.name)
        return out, calls

    def test_lookup_fallback_raises_a_live_version(self):
        for k in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_PRIVATE_KEY", "CI_BUNDLE_ID"): os.environ.pop(k, None)
        out, calls = self._run_with(lookup={"resultCount": 1, "results": [{"bundleId": "com.example.app", "version": "1.0.3"}]})
        self.assertEqual(nv.current_version(out), "1.0.4")
        self.assertIn("bundleId=com.example.app", calls[0])
        out, _ = self._run_with(lookup={"resultCount": 1, "results": [{"bundleId": "com.example.app", "version": "1.0.2"}]})
        self.assertEqual(out, PROJECT)
        out, _ = self._run_with(lookup={"resultCount": 0, "results": []})
        self.assertEqual(out, PROJECT)
        out, _ = self._run_with(lookup={"resultCount": 1, "results": [{"bundleId": "com.someone.else", "version": "9.0"}]})
        self.assertEqual(out, PROJECT)

    def test_offline_changes_nothing(self):
        for k in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_PRIVATE_KEY", "CI_BUNDLE_ID"): os.environ.pop(k, None)
        out, _ = self._run_with(lookup=None)
        self.assertEqual(out, PROJECT)

    def test_skip_switch(self):
        os.environ["CI_SKIP_VERSION_BUMP"] = "1"
        try:
            out, calls = self._run_with(lookup={"results": [{"bundleId": "com.example.app", "version": "1.0.3"}]})
        finally:
            os.environ.pop("CI_SKIP_VERSION_BUMP")
        self.assertEqual(out, PROJECT); self.assertEqual(calls, [])

    @unittest.skipUnless(shutil.which("openssl"), "needs openssl")
    def test_app_store_connect_sees_unreleased_approvals(self):
        with tempfile.TemporaryDirectory() as d:
            key = os.path.join(d, "k.p8")
            subprocess.run(["openssl", "genpkey", "-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-256", "-out", key], check=True)
            os.environ.update(ASC_KEY_ID="K", ASC_ISSUER_ID="I", ASC_PRIVATE_KEY=open(key).read())
            os.environ.pop("CI_BUNDLE_ID", None)
            def asc(url):
                if "/v1/apps?" in url:
                    return {"data": [{"id": "123", "attributes": {"bundleId": "com.example.app"}}]}
                self.assertIn("/v1/apps/123/appStoreVersions", url)
                self.assertIn("filter[platform]=IOS", url)
                return {"data": [{"attributes": {"versionString": "1.0.3", "appStoreState": "PENDING_DEVELOPER_RELEASE"}}]}
            try:
                out, calls = self._run_with(asc=asc, lookup={"results": []})
            finally:
                for k in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_PRIVATE_KEY"): os.environ.pop(k, None)
            self.assertEqual(nv.current_version(out), "1.0.4")
            self.assertFalse(any("itunes" in c for c in calls))

    def test_app_store_connect_error_falls_back_to_lookup(self):
        os.environ.update(ASC_KEY_ID="K", ASC_ISSUER_ID="I", ASC_PRIVATE_KEY="not a key")
        try:
            out, calls = self._run_with(asc=lambda u: {}, lookup={"results": [{"bundleId": "com.example.app", "version": "1.0.3"}]})
        finally:
            for k in ("ASC_KEY_ID", "ASC_ISSUER_ID", "ASC_PRIVATE_KEY"): os.environ.pop(k, None)
        self.assertEqual(nv.current_version(out), "1.0.4")

    @unittest.skipUnless(shutil.which("openssl"), "needs openssl")
    def test_token_signature_verifies(self):
        with tempfile.TemporaryDirectory() as d:
            key = os.path.join(d, "k.p8")
            subprocess.run(["openssl", "genpkey", "-algorithm", "EC", "-pkeyopt", "ec_paramgen_curve:P-256", "-out", key], check=True)
            subprocess.run(["openssl", "pkey", "-in", key, "-pubout", "-out", key + ".pub"], check=True)
            with open(key) as f:
                flat = f.read().replace("\n", "")
            jwt = nv.token("KEY123", "issuer-1", flat)
            head, body, sig = jwt.split(".")
            raw = base64.urlsafe_b64decode(sig + "=" * (-len(sig) % 4))
            self.assertEqual(len(raw), 64)
            claims = json.loads(base64.urlsafe_b64decode(body + "=" * (-len(body) % 4)))
            self.assertEqual(claims["aud"], "appstoreconnect-v1")
            # Back to DER and check it with the public key.
            def der_int(b):
                b = b.lstrip(b"\x00") or b"\x00"
                if b[0] & 0x80: b = b"\x00" + b
                return b"\x02" + bytes([len(b)]) + b
            seq = der_int(raw[:32]) + der_int(raw[32:])
            der = b"\x30" + bytes([len(seq)]) + seq
            sigfile = os.path.join(d, "sig")
            with open(sigfile, "wb") as f:
                f.write(der)
            ok = subprocess.run(["openssl", "dgst", "-sha256", "-verify", key + ".pub", "-signature", sigfile],
                                input=(head + "." + body).encode(), capture_output=True)
            self.assertEqual(ok.returncode, 0, ok.stdout + ok.stderr)

    def test_signature_conversion(self):
        r = b"\x01" * 32
        s = b"\x00" + b"\x80" + b"\x02" * 31  # leading zero byte, as DER adds for a high bit
        der = b"\x30" + bytes([4 + 32 + 33]) + b"\x02\x20" + r + b"\x02\x21" + s
        self.assertEqual(nv.der_to_raw(der), r + s[1:])

    def test_key_without_line_breaks_becomes_a_pem(self):
        body = "A" * 100
        flat = "-----BEGIN PRIVATE KEY-----" + body + "-----END PRIVATE KEY-----"
        p = nv.pem(flat)
        self.assertTrue(p.startswith("-----BEGIN PRIVATE KEY-----\n" + "A" * 64 + "\n"))
        self.assertTrue(p.endswith("\n-----END PRIVATE KEY-----\n"))


if __name__ == "__main__":
    unittest.main()

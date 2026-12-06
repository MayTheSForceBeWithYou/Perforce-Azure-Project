"""tools/publish.py: what gets uploaded where, without touching Azure."""
import contextlib
import io
import json
import pathlib
import tempfile
import unittest

from helpers import GAME  # noqa: F401  (puts tools/ on the import path)

import publish  # noqa: E402


class FakeResponse(io.BytesIO):
    status = 201

    def __enter__(self):
        return self

    def __exit__(self, *exc):
        return False


class Publish(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.out = pathlib.Path(self.tmp.name)
        self.requests = []

    def tearDown(self):
        self.tmp.cleanup()

    def opener(self, req, timeout=0):
        self.requests.append(req)
        if req.full_url.startswith("http://169.254.169.254"):
            return FakeResponse(json.dumps({"access_token": "tok"}).encode())
        return FakeResponse(b"")

    def write_info(self, result):
        info = {"project": "lantern-keeper", "changelist": "42", "build_number": "7", "result": result,
                "package": "lantern-keeper-1.0.0-b7-cl42.zip" if result == "SUCCESS" else None}
        (self.out / "build-info.json").write_text(json.dumps(info), encoding="utf-8")
        if result == "SUCCESS":
            (self.out / info["package"]).write_bytes(b"zip")

    def run_publish(self):
        with contextlib.redirect_stdout(io.StringIO()):
            return publish.main(["--out", str(self.out), "--account", "stacct"], opener=self.opener)

    def test_success_uploads_package_and_metadata_with_a_managed_identity_token(self):
        self.write_info("SUCCESS")
        self.assertEqual(self.run_publish(), 0)
        imds, pkg, meta = self.requests
        self.assertEqual(imds.get_header("Metadata"), "true")
        self.assertEqual(pkg.full_url, "https://stacct.blob.core.windows.net/artifacts/lantern-keeper/cl42/b7/lantern-keeper-1.0.0-b7-cl42.zip")
        self.assertEqual(meta.full_url, "https://stacct.blob.core.windows.net/build-metadata/lantern-keeper/b7-cl42.json")
        for req in (pkg, meta):
            self.assertEqual(req.get_method(), "PUT")
            self.assertEqual(req.get_header("Authorization"), "Bearer tok")
            self.assertEqual(req.get_header("X-ms-blob-type"), "BlockBlob")

    def test_a_failed_build_publishes_only_its_metadata(self):
        self.write_info("FAILURE")
        self.assertEqual(self.run_publish(), 0)
        self.assertEqual([r.full_url.split("/")[3] for r in self.requests[1:]], ["build-metadata"])

    def test_a_refused_upload_still_publishes_the_rest_and_fails(self):
        import urllib.error
        self.write_info("SUCCESS")

        def refusing(req, timeout=0):
            if "/artifacts/" in req.full_url:
                self.requests.append(req)
                raise urllib.error.HTTPError(req.full_url, 403, "AuthorizationPermissionMismatch", {}, None)
            return self.opener(req, timeout)
        with contextlib.redirect_stdout(io.StringIO()), contextlib.redirect_stderr(io.StringIO()):
            rc = publish.main(["--out", str(self.out), "--account", "stacct"], opener=refusing)
        self.assertEqual(rc, 1)
        self.assertEqual([r.full_url.split("/")[3] for r in self.requests[1:]], ["artifacts", "build-metadata"])

    def test_without_an_account_nothing_is_sent(self):
        self.write_info("SUCCESS")
        with contextlib.redirect_stdout(io.StringIO()):
            self.assertEqual(publish.main(["--out", str(self.out), "--account", ""], opener=self.opener), 1)
        self.assertEqual(self.requests, [])


if __name__ == "__main__":
    unittest.main()

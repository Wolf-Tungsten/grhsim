"""Regression checks for the GRHSIM release policy."""
import unittest

from audit import check_zlib, violations


class AuditTest(unittest.TestCase):
    def setUp(self):
        self.extension = {"needed": ["libwolvrix-lib.so"], "search_paths": ["$ORIGIN"]}
        self.abi = {"overall_tag": "manylinux_2_35_x86_64", "unsupported_isa": False,
                    "external_libs": {}}
        self.report = {
            "tags": ["cp310-cp310-manylinux_2_35_x86_64"],
            "libraries": {
                "grhsim/bin/svvm": {"needed": ["libc.so.6"], "search_paths": []},
                "grhsim/wolvrix/_wolvrix.so": self.extension,
                "grhsim/wolvrix/libwolvrix-lib.so": {"needed": ["libc.so.6"], "search_paths": ["$ORIGIN"]},
            },
            "auditwheel": self.abi,
        }

    def test_baseline(self):
        self.assertEqual(list(violations(self.report)), [])

    def test_system_zlib(self):
        check_zlib(["grhsim/lib/libwolvrix-libfst.a", "grhsim/include/fstapi.h"])
        for path in ("include/zlib.h", "include/zconf.h", "lib/libz.a",
                     "lib/libz.so.1", "grhsim.libs/libz-abcd1234.so.1.2.11"):
            with self.subTest(path=path), self.assertRaises(ValueError):
                check_zlib([path])

    def test_wrong_tags(self):
        for tag in ("cp310-cp310-linux_x86_64", "cp311-cp311-manylinux_2_35_x86_64",
                    "cp310-abi3-manylinux_2_35_x86_64",
                    "cp310-cp310-manylinux_2_28_x86_64"):
            with self.subTest(tag=tag):
                self.report["tags"] = [tag]
                self.assertTrue(list(violations(self.report)))

    def test_platform(self):
        for key, value in (("overall_tag", "manylinux_2_36_x86_64"),
                           ("overall_tag", "linux_x86_64"), ("unsupported_isa", True),
                           ("external_libs", {"libhwloc.so.15": None})):
            with self.subTest(key=key, value=value):
                self.report["auditwheel"] = {**self.abi, key: value}
                self.assertTrue(list(violations(self.report)))

    def test_dynamic_dependencies(self):
        self.extension["needed"].append("libstdc++.so.6")
        self.assertTrue(list(violations(self.report)))

    def test_runtime_path(self):
        self.extension["search_paths"].append("/src/build")
        self.assertTrue(list(violations(self.report)))

    def test_missing_library(self):
        del self.report["libraries"]["grhsim/wolvrix/libwolvrix-lib.so"]
        self.assertTrue(list(violations(self.report)))

    def test_svvm(self):
        runtime = self.report["libraries"]["grhsim/bin/svvm"]
        runtime["search_paths"].append("/src/build")
        self.assertTrue(list(violations(self.report)))
        del self.report["libraries"]["grhsim/bin/svvm"]
        self.assertTrue(list(violations(self.report)))


if __name__ == "__main__":
    unittest.main()

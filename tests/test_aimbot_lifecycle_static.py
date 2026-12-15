#!/usr/bin/env python3
"""Static regression checks for the Aimbot lifecycle/hook ownership contract.

Run from the repository root:
    python3 tests/test_aimbot_lifecycle_static.py

These checks do not emulate Roblox, Luau, or executor hook behavior.
"""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


def source(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


class AimbotLifecycleStaticTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.detect = source("Core/AimDetect.luau")
        cls.engine = source("Core/AimEngine.luau")
        cls.lifecycle = source("Core/Lifecycle.luau")
        cls.feature = source("Features/Universal/Aimbot.luau")

    def test_detect_rejects_inactive_engine_before_capability_access(self):
        body = self.detect.split("function Detect:InstallHooks", 1)[1].split("\nend", 1)[0]
        guard = 'if type(engine) ~= "table" or engine.Running ~= true or engine.Stopped == true then'
        self.assertIn(guard, body)
        self.assertLess(body.index(guard), body.index("local hooking ="))

    def test_engine_retry_entry_points_reject_inactive_engine(self):
        maybe = self.engine.split("function Engine:_maybeInstallHooks", 1)[1].split("\nend", 1)[0]
        force = self.engine.split("function Engine:ForceInstallHooks", 1)[1].split("\nend", 1)[0]
        guard = "if not self.Running or self.Stopped then return false end"
        self.assertIn(guard, maybe)
        self.assertLess(maybe.index(guard), maybe.index("self.HookAttempted"))
        self.assertIn(guard, force)
        self.assertLess(force.index(guard), force.index("self.HookAttempted = false"))
        self.assertIn("return true", force)

    def test_shared_hook_ownership_is_exclusive_and_fails_closed(self):
        self.assertIn('claimable("NamecallOwner", "Namecall")', self.detect)
        self.assertIn('claimable("IndexOwner", "Index")', self.detect)
        self.assertIn("shared.NamecallOwner = engine", self.detect)
        self.assertIn("shared.IndexOwner = engine", self.detect)
        self.assertIn("existing shared silent-hook callback has no verifiable owner", self.detect)
        self.assertIn("owned by another active or unverifiable Aimbot engine", self.detect)

    def test_index_failure_rolls_back_both_callback_slots(self):
        failure = self.detect.split('return false, "index hook failed:', 1)[0][-1800:]
        self.assertIn("indexActive = false", failure)
        self.assertIn("namecallActive = false", failure)
        self.assertIn("shared.Index == indexCallback", failure)
        self.assertIn("shared.Namecall == namecallCallback", failure)
        self.assertIn("shared.IndexOwner == engine", failure)
        self.assertIn("shared.NamecallOwner == engine", failure)

    def test_same_engine_predecessors_are_not_self_chained(self):
        self.assertIn(
            "local previousNamecall\n\tif shared.NamecallOwner ~= engine then\n\t\tpreviousNamecall = shared.Namecall\n\tend",
            self.detect,
        )
        self.assertIn(
            "if shared.IndexOwner ~= engine then\n\t\t\tpreviousIndex = shared.Index\n\t\tend",
            self.detect,
        )
        self.assertNotIn("shared.NamecallOwner == engine and nil or shared.Namecall", self.detect)
        self.assertNotIn("shared.IndexOwner == engine and nil or shared.Index", self.detect)

    def test_cleanup_releases_only_callbacks_still_owned(self):
        cleanup = self.detect.split("self.Scope:OnCleanup(function()", 1)[1].split("\n\tend)", 1)[0]
        self.assertIn("if shared.Namecall == namecallCallback then", cleanup)
        self.assertIn("if shared.NamecallOwner == engine then shared.NamecallOwner = nil end", cleanup)
        self.assertIn("if shared.Index == indexCallback then", cleanup)
        self.assertIn("if shared.IndexOwner == engine then shared.IndexOwner = nil end", cleanup)

    def test_lifecycle_always_cleans_run_scope_on_stop(self):
        stop = self.lifecycle.split("function Lifecycle:Stop", 1)[1].split("\nend", 1)[0]
        self.assertIn("rec.Run:Cleanup()", stop)
        self.assertLess(stop.index("rec.Run:Cleanup()"), stop.index('self:_set(name, rec, "Stopped")'))

    def test_feature_converts_engine_start_failure_to_lifecycle_failure(self):
        self.assertIn("local started = engine:Start()", self.feature)
        self.assertIn("if not started then", self.feature)
        self.assertIn("failed to start", self.feature)


    def test_shared_hook_slots_are_owned_by_one_source_module(self):
        expected = {"Core/AimDetect.luau"}
        references = set()
        keys = ("NamecallOwner", "IndexOwner", "shared.Namecall", "shared.Index",
                "NamecallInstalled", "IndexInstalled")
        for path in ROOT.rglob("*.luau"):
            if path.name == "Jkrouzt.bundle.luau":
                continue
            body = path.read_text(encoding="utf-8")
            if any(key in body for key in keys):
                references.add(path.relative_to(ROOT).as_posix())
        self.assertEqual(references, expected)

    def test_hook_installed_flags_only_set_after_valid_wrapper(self):
        namecall = self.detect.split("if not shared.NamecallInstalled then", 1)[1].split("\n\tend", 1)[0]
        index = self.detect.split("if not shared.IndexInstalled then", 1)[1].split("\n\t\tend", 1)[0]
        self.assertIn("type(previous) ~= \"function\"", namecall)
        self.assertLess(namecall.index("type(previous) ~= \"function\""), namecall.index("shared.NamecallInstalled = true"))
        self.assertIn("type(previousIndexHook) == \"function\"", index)
        self.assertLess(index.index("type(previousIndexHook) == \"function\""), index.index("shared.IndexInstalled = true"))

    def test_cleanup_deactivates_callbacks_before_restoring_slots(self):
        cleanup = self.detect.split("self.Scope:OnCleanup(function()", 1)[1].split("\n\tend)", 1)[0]
        self.assertLess(cleanup.index("namecallActive = false"), cleanup.index("if shared.Namecall == namecallCallback then"))
        self.assertLess(cleanup.index("indexActive = false"), cleanup.index("if shared.Index == indexCallback then"))

    def test_install_hooks_is_idempotent_for_same_detect_instance(self):
        body = self.detect.split("function Detect:InstallHooks", 1)[1].split("\nend", 1)[0]
        self.assertIn("if self.HooksInstalled then return true end", body)
        self.assertLess(body.index("if self.HooksInstalled then return true end"),
                        body.index("local function claimable"))


if __name__ == "__main__":
    unittest.main(verbosity=2)

#!/usr/bin/env python3
"""Static contract checks for the V2.24.2 M7 + V5.1.0 aimbot integration."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]


def read(path: str) -> str:
    return (ROOT / path).read_text(encoding="utf-8")


class AimbotM7IntegrationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.feature = read("Features/Universal/Aimbot.luau")
        cls.universal = read("Games/Universal.luau")
        cls.defaults = read("Config/Defaults.luau")
        cls.engine = read("Core/AimEngine.luau")
        cls.detect = read("Core/AimDetect.luau")

    def test_runtime_version(self):
        self.assertIn('Version = "2.24.5"', self.defaults)

    def test_pc_and_mobile_definitions_share_stable_engine(self):
        self.assertIn('local AimEngine = ctx.Require("Core/AimEngine")', self.feature)
        self.assertIn('return { definition("PC"), definition("Mobile") }', self.feature)
        self.assertIn('Name = mobile and "AimbotMobile" or "Aimbot"', self.feature)
        self.assertIn('AimEngine.new(env, { Platform = platform', self.feature)

    def test_m7_registry_master_switches_are_preserved(self):
        self.assertIn('Caption = mobile and "Mobile master switch" or "PC master switch"', self.feature)
        self.assertIn('Name = mobile and "Mobile Aimbot" or "PC Aimbot"', self.feature)
        self.assertLess(
            self.feature.index('Caption = mobile and "Mobile master switch" or "PC master switch"'),
            self.feature.index('dropdown(prefix, mobile and "Activation" or "Activation mode"'),
        )
        self.assertIn('DefaultState = false', self.feature)

    def test_duplicate_mobile_module_is_not_registered(self):
        self.assertNotIn('"Features/Universal/AimbotMobile"', self.universal)
        self.assertFalse((ROOT / "Features/Universal/AimbotMobile.luau").exists())

    def test_stable_lifecycle_and_hook_ownership_are_present(self):
        self.assertIn("RuntimeGeneration", self.engine)
        self.assertIn("function Engine:ForceInstallHooks()", self.engine)
        tracker = read("Core/EntityTracker.luau")
        self.assertIn("function Tracker:DropSubtree(instance)", tracker)
        self.assertIn("shared.NamecallOwner = engine", self.detect)
        self.assertIn("shared.IndexOwner = engine", self.detect)
        self.assertIn("runtime.aimHooking.consent", self.engine)

    def test_m7_universal_modules_remain_registered(self):
        self.assertIn('"Features/Universal/ToolUtilities"', self.universal)
        self.assertIn('"Features/Universal/SharedReach"', self.universal)
        self.assertIn('"Features/Universal/Server"', self.universal)


if __name__ == "__main__":
    unittest.main(verbosity=2)

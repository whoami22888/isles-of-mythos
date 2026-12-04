"""Focused fail-closed tests for the non-visual continuous Godot capture screen."""
import importlib.util
import contextlib
import io
from pathlib import Path
import sys
import tempfile
import unittest
from unittest import mock

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "scripts" / "check_capture_continuity.py"
WORKFLOW = ROOT / ".github" / "workflows" / "iom-coastal-ship-fx.yml"
SEQUENCE = ROOT / "client-godot" / "tests" / "render_coastal_fx_sequence.gd"
SPEC = importlib.util.spec_from_file_location("check_capture_continuity", SOURCE)
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class CaptureContinuityTests(unittest.TestCase):
    def write_frames(self, directory, values, width=8, height=8):
        for index, value in enumerate(values):
            (Path(directory) / f"frame_{index:04d}.rgba").write_bytes(
                bytes((value, value, value, 255)) * (width * height)
            )

    @staticmethod
    def spec(folder, frames=6, **overrides):
        values = {
            "folder": Path(folder),
            "frames": frames,
            "width": 8,
            "height": 8,
            "segment_size": 2,
        }
        values.update(overrides)
        return MODULE.CaptureSpec(**values)

    def test_unbroken_capture_passes_screening_only(self):
        with tempfile.TemporaryDirectory() as folder:
            self.write_frames(folder, [20, 21, 22, 23, 24, 25])
            result = MODULE.verify(self.spec(folder))
            self.assertEqual(result["result"], "PASS_SCREENING_NOT_VISUAL_ACCEPTANCE")
            self.assertEqual(set(result["boundaries"]), {"1->2", "3->4"})

    def test_discontinuous_checkpoint_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            self.write_frames(folder, [20, 21, 230, 231, 232, 233])
            with self.assertRaisesRegex(ValueError, "boundary discontinuity"):
                MODULE.verify(self.spec(folder))

    def test_lighting_seam_rejected_even_when_global_delta_is_small(self):
        with tempfile.TemporaryDirectory() as folder:
            self.write_frames(folder, [20, 21, 29, 30, 31, 32])
            with self.assertRaisesRegex(ValueError, "lighting discontinuity"):
                MODULE.verify(self.spec(
                    folder, lighting_roi=(0, 0, 8, 8), max_luma_jump=5.0
                ))

    def test_stable_lighting_boundary_passes(self):
        with tempfile.TemporaryDirectory() as folder:
            self.write_frames(folder, [20, 21, 22, 23, 24, 25])
            result = MODULE.verify(self.spec(folder, lighting_roi=(0, 0, 8, 8)))
            self.assertEqual(result['lighting_boundaries']['1->2'], 1.0)

    def test_missing_frame_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            self.write_frames(folder, [20, 21, 22, 23, 24])
            with self.assertRaisesRegex(ValueError, "missing or malformed frame 5"):
                MODULE.verify(self.spec(folder))

    def test_corrupted_frame_size_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            self.write_frames(folder, [20, 21, 22, 23, 24, 25])
            (Path(folder) / "frame_0003.rgba").write_bytes(b"bad")
            with self.assertRaisesRegex(ValueError, "missing or malformed frame 3"):
                MODULE.verify(self.spec(folder))

    def test_far_ocean_keeps_same_sea_level_across_wave_lod_boundary(self):
        """Keep the far-ocean sea-level offset constant across wave LOD transitions."""
        # Structural regression only: actual Godot footage remains the visual gate.
        shader = (Path(__file__).resolve().parents[2]
                  / "client-godot/shaders/ocean_surface.gdshader").read_text()
        # The 0.18 m base offset must be applied in full at every envelope; only
        # the animated wave offset is faded. Fading the base too created a visible
        # rectangular height shelf at the near-patch boundary.
        self.assertIn("vec3 world_base_offset = vec3(0.0, 0.18, 0.0);", shader)
        self.assertIn("(world_base_offset + world_wave_offset * envelope)", shader)
        self.assertNotIn("(world_base_offset + world_wave_offset) * envelope", shader)
        # Mirror the shader formula: vertex_y = mesh_y + 0.18 + wave * envelope.
        # The water mesh sits at SEA_LEVEL - 0.18, so with no waves the far ocean
        # must sit at SEA_LEVEL for every envelope; only the wave term may move.
        sea_level = -0.35
        mesh_y = sea_level - 0.18
        wave = 0.12
        for envelope in (0.0, 0.25, 0.5, 1.0):
            vertex_y = mesh_y + 0.18 + wave * envelope
            self.assertAlmostEqual(vertex_y - wave * envelope, sea_level)

    def test_invalid_geometry_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            with self.assertRaisesRegex(ValueError, "invalid capture geometry"):
                MODULE.verify(self.spec(folder, frames=5))

    def test_invalid_lighting_roi_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            with self.assertRaisesRegex(ValueError, "invalid lighting ROI"):
                MODULE.verify(self.spec(folder, lighting_roi=(0, 0, 9, 8)))

    def test_nonfinite_lighting_threshold_rejected(self):
        with tempfile.TemporaryDirectory() as folder:
            with self.assertRaisesRegex(ValueError, "invalid lighting ROI"):
                MODULE.verify(self.spec(
                    folder, lighting_roi=(0, 0, 8, 8), max_luma_jump=float("inf")
                ))

    def test_cli_rejects_infinite_lighting_threshold(self):
        with tempfile.TemporaryDirectory() as folder:
            arguments = [
                str(SOURCE), folder, "--frames", "6", "--width", "8",
                "--height", "8", "--segment-size", "2",
                "--lighting-roi", "0,0,8,8", "--max-luma-jump", "inf",
            ]
            stderr = io.StringIO()
            with mock.patch.object(sys, "argv", arguments), contextlib.redirect_stderr(stderr):
                self.assertEqual(1, MODULE.main())
            self.assertIn("invalid lighting ROI", stderr.getvalue())

    def test_cli_rejects_non_integer_lighting_roi(self):
        with tempfile.TemporaryDirectory() as folder:
            arguments = [str(SOURCE), folder, "--lighting-roi", "0,0,a,8"]
            stderr = io.StringIO()
            with mock.patch.object(sys, "argv", arguments), contextlib.redirect_stderr(stderr):
                self.assertEqual(1, MODULE.main())
            self.assertIn("lighting ROI requires integer x0,y0,x1,y1", stderr.getvalue())


    def test_two_lighting_seams_are_rejected_even_when_global_delta_is_small(self):
        """Reproduce the two observed 24-frame renderer-reset lighting jumps."""
        with tempfile.TemporaryDirectory() as folder:
            values = [170] * 4 + [121] * 4 + [162] * 4
            for index, value in enumerate(values):
                frame = bytearray(bytes((50, 50, 50, 255)) * 64)
                for y_coord in range(4, 8):
                    for x_coord in range(8):
                        offset = (y_coord * 8 + x_coord) * 4
                        frame[offset:offset + 4] = bytes((value, value, value, 255))
                (Path(folder) / f"frame_{index:04d}.rgba").write_bytes(frame)
            with self.assertRaisesRegex(
                ValueError,
                r"lighting discontinuity.*3->4.*49\.0.*7->8.*41\.0",
            ):
                MODULE.verify(self.spec(
                    folder,
                    frames=12,
                    segment_size=4,
                    lighting_roi=(0, 4, 8, 8),
                    max_luma_jump=5.0,
                ))

    def test_workflow_and_renderer_require_one_continuous_process(self):
        """Prevent reintroducing worker partitions that reset directional shadows."""
        workflow = WORKFLOW.read_text(encoding="utf-8")
        capture_job = workflow.split("  capture:\n", 1)[1].split("  assemble:\n", 1)[0]
        self.assertNotIn("matrix:", capture_job)
        self.assertNotIn("\\${{", workflow)
        self.assertIn('IOM_FX_START_FRAME: "0"', capture_job)
        self.assertIn('IOM_FX_END_FRAME: "72"', capture_job)
        self.assertIn("internal-coastal-frames", capture_job)
        self.assertIn("--display-driver x11", capture_job)
        self.assertIn("--rendering-method mobile", capture_job)
        self.assertIn("--rendering-driver vulkan", capture_job)
        self.assertIn("VK_ICD_FILENAMES=$lvp_icd", workflow)
        self.assertIn("sha256sum frame_*.rgba render.log > SHA256SUMS", capture_job)
        self.assertIn(
            "grep -Fx 'IOM_INTERNAL_RENDERER driver=vulkan method=mobile' "
            '"$source_dir/render.log"',
            workflow,
        )
        self.assertNotIn("render=Mobile Vulkan llvmpipe software", workflow)
        sequence = SEQUENCE.read_text(encoding="utf-8")
        self.assertIn("RenderingServer.get_current_rendering_method()", sequence)
        self.assertIn("RenderingServer.get_current_rendering_driver_name()", sequence)
        self.assertIn("IOM_INTERNAL_RENDERER driver=%s method=%s", sequence)
        self.assertIn(
            "start_frame != 0 or end_frame != FRAME_COUNT",
            sequence,
        )
        self.assertNotIn("frame_number < start_frame", sequence)


if __name__ == "__main__":
    unittest.main()

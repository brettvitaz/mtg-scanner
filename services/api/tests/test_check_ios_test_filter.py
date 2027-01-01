"""Checks that a test filter naming a missing iOS test is refused, and that every real one is accepted."""

import importlib.util
from pathlib import Path

import pytest

SCRIPT = Path(__file__).resolve().parents[3] / "scripts" / "check_ios_test_filter.py"
SPEC = importlib.util.spec_from_file_location("check_ios_test_filter", SCRIPT)
assert SPEC and SPEC.loader
check = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(check)


@pytest.fixture(autouse=True)
def sources(tmp_path: Path, monkeypatch: pytest.MonkeyPatch) -> None:
    (tmp_path / "Tests.swift").write_text("""
class SharedTestCase: XCTestCase {
    func testShared() {}
}
@MainActor
final class CropTests: SharedTestCase {
    @MainActor func testOne() async throws {}
    func helper() {}
}
final class OtherTests: XCTestCase {
    func testOther() {}
}
extension CropTests {
    func testTwo() {}
}
""")
    monkeypatch.setattr(check, "TARGETS", {"Kit": tmp_path})


@pytest.mark.parametrize("names", [
    [], ["Kit"], ["Kit/CropTests"], ["Kit/CropTests/testOne"], ["Kit/CropTests/testOne()"],
    ["Kit/CropTests/testTwo"], ["Kit/CropTests/testShared"], ["Kit/CropTests", "Kit/OtherTests"],
])
def test_real_tests_are_accepted(names: list[str]) -> None:
    assert check.main(names) == 0


@pytest.mark.parametrize("names", [
    ["CropTests"], ["Kit/Missing"], ["Kit/CropTests/testMissing"], ["Kit/CropTests/testOther"],
    ["Kit/CropTests/helper"], ["Kit/CropTests,Kit/OtherTests"], ["Kit/CropTests", "Kit/Missing"],
    ["Kit/CropTests/testOne/more"], ["Kit/"],
])
def test_anything_else_is_refused(names: list[str], capsys: pytest.CaptureFixture[str]) -> None:
    assert check.main(names) == 1
    assert names[-1] in capsys.readouterr().err

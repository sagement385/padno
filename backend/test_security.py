"""Padno backend security and functional smoke tests (stdlib urllib, zero extra deps)."""

import json
import urllib.error
import urllib.request

import math_grader
import timely_ai_client


def main() -> None:
    # 1. SymPy RCE & DoS hardening
    rce = math_grader.grade_math_equivalence("__import__('os').system('id')", "x + 1")
    assert not rce["isEquivalent"], "RCE payload must be rejected"

    dos = math_grader.grade_math_equivalence("9**9**9", "x")
    assert not dos["isEquivalent"], "Chained power DoS must be rejected"

    big_exp = math_grader.grade_math_equivalence("2**99999", "x")
    assert not big_exp["isEquivalent"], "Large exponent DoS must be rejected"

    valid = math_grader.grade_math_equivalence(
        "0.622 * p_v / (-p_v + p)", "0.622 * p_v / (p - p_v)"
    )
    assert valid["isEquivalent"], f"Valid math equivalence failed: {valid}"

    # 2. SSRF & URL host allowlist hardening
    for bad_url in [
        "http://169.254.169.254/latest/meta-data",
        "http://127.0.0.1:8000/health",
        "https://192.168.1.1/v1",
        "https://evil.example.com/v1",
        "https://hello.timelyai.io:8443/api",
        "https://hello.timelyai.io/api?x=1",
        "https://hello.timelyai.io/api/../secret",
    ]:
        blocked = False
        try:
            timely_ai_client.validate_ai_base_url(bad_url)
        except ValueError:
            blocked = True
        assert blocked, f"Unsafe URL was NOT blocked: {bad_url}"

    ok_url = timely_ai_client.validate_ai_base_url(
        "https://hello.timelyai.io/api/v2/chat/direct/openai/v1"
    )
    assert ok_url.startswith("https://hello.timelyai.io")

    # 3. Live FastAPI security headers & SSRF rejection
    with urllib.request.urlopen("http://127.0.0.1:8000/health", timeout=5) as resp:
        assert resp.status == 200
        assert resp.headers.get("X-Content-Type-Options") == "nosniff"
        assert resp.headers.get("X-Frame-Options") == "SAMEORIGIN"
        assert resp.headers.get("Referrer-Policy") == "no-referrer"
        body = json.loads(resp.read().decode("utf-8"))
        assert body.get("service") == "padno", f"Unexpected service: {body}"

    req = urllib.request.Request(
        "http://127.0.0.1:8000/api/ai/test",
        data=json.dumps({
            "provider": "timely_openai",
            "baseUrl": "https://evil.example.com/v1",
            "model": "gpt-4o-mini",
        }).encode("utf-8"),
        headers={
            "Content-Type": "application/json",
            "X-Padno-AI-Key": "dummy-test-key",
        },
        method="POST",
    )
    with urllib.request.urlopen(req, timeout=5) as resp:
        data = json.loads(resp.read().decode("utf-8"))
        assert data.get("ok") is False, f"SSRF test should fail: {data}"

    print("PADNO_BACKEND_SECURITY_TESTS=ALL_PASS")


if __name__ == "__main__":
    main()

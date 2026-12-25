"""
Padno Unified AI Client (Timely AI / OpenAI / Gemini / Anthropic).
Validates outbound AI endpoints against an HTTPS host allowlist to prevent SSRF,
reads credentials from backend/.env or per-request headers without logging keys.
"""

from __future__ import annotations

import asyncio
import ipaddress
import json
import os
import re
import time
import urllib.error
import urllib.parse
import urllib.request
from dataclasses import dataclass
from pathlib import Path
from typing import Any

PROVIDER_DEFAULTS: dict[str, tuple[str, str]] = {
    "timely_openai": (
        "https://hello.timelyai.io/api/v2/chat/direct/openai/v1",
        "gpt-4o-mini",
    ),
    "timely_google": (
        "https://hello.timelyai.io/api/v2/chat/direct/google",
        "gemini-2.5-flash",
    ),
    "timely_anthropic": (
        "https://hello.timelyai.io/api/v2/chat/direct/anthropic",
        "claude-3-5-haiku-latest",
    ),
    "openai_direct": (
        "https://api.openai.com/v1",
        "gpt-4o-mini",
    ),
    "google_direct": (
        "https://generativelanguage.googleapis.com",
        "gemini-2.5-flash-lite",
    ),
}

DEFAULT_ALLOWED_AI_HOSTS: frozenset[str] = frozenset({
    "hello.timelyai.io",
    "api.openai.com",
    "generativelanguage.googleapis.com",
    "api.anthropic.com",
})


def _load_dotenv_file() -> dict[str, str]:
    """Reads backend/.env on demand without mutating or printing secrets."""
    env_path = Path(__file__).resolve().parent / ".env"
    values: dict[str, str] = {}
    if not env_path.exists():
        return values
    try:
        for raw_line in env_path.read_text(encoding="utf-8").splitlines():
            line = raw_line.strip()
            if not line or line.startswith("#") or "=" not in line:
                continue
            k, v = line.split("=", 1)
            k = k.strip()
            v = v.strip().strip('"').strip("'")
            if k:
                values[k] = v
    except Exception:
        pass
    return values


def _env_get(key: str, default: str = "") -> str:
    val = os.environ.get(key)
    if val:
        return val.strip()
    return _load_dotenv_file().get(key, default).strip()


def _allowed_hosts() -> set[str]:
    hosts = set(DEFAULT_ALLOWED_AI_HOSTS)
    extra = _env_get("PADNO_ALLOWED_AI_HOSTS", "")
    if extra:
        for h in extra.split(","):
            cleaned = h.strip().lower()
            if cleaned:
                hosts.add(cleaned)
    return hosts


def validate_ai_base_url(url: str) -> str:
    """Rejects non-HTTPS, non-443, credentialed, query/traversal, private-IP, or non-allowlisted URLs."""
    parsed = urllib.parse.urlparse(url.strip())
    if parsed.scheme != "https" or not parsed.hostname:
        raise ValueError("허용되지 않은 AI 서버 주소입니다 (HTTPS 필수).")
    if parsed.port not in (None, 443):
        raise ValueError("표준 HTTPS 포트(443)만 허용됩니다.")
    if parsed.username or parsed.password:
        raise ValueError("AI 서버 주소에 인증 정보를 포함할 수 없습니다.")
    if parsed.query or parsed.fragment or ".." in parsed.path:
        raise ValueError("올바르지 않은 AI 서버 경로입니다.")
    host = parsed.hostname.lower()
    try:
        ipaddress.ip_address(host)
        raise ValueError("직접 IP 주소로의 AI 프록시 호출은 허용되지 않습니다.")
    except ValueError as err:
        if "허용되지 않습니다" in str(err):
            raise
    if host not in _allowed_hosts():
        raise ValueError(f"허용된 AI 호스트 목록에 없는 주소입니다: {host}")
    return url.strip().rstrip("/")


@dataclass
class ResolvedAiConfig:
    provider: str
    base_url: str
    model: str
    api_key: str
    source: str  # "request" | "server_env" | "none"


def resolve_ai_config(
    *,
    provider: str | None = None,
    base_url: str | None = None,
    model: str | None = None,
    request_api_key: str | None = None,
) -> ResolvedAiConfig:
    req_key = (request_api_key or "").strip()
    env_prov = (_env_get("TIMELY_PROVIDER", "timely_openai") or "timely_openai").strip()
    if env_prov not in PROVIDER_DEFAULTS:
        env_prov = "timely_openai"

    if req_key:
        prov = (provider or env_prov).strip()
        if prov not in PROVIDER_DEFAULTS:
            prov = "timely_openai"
        def_url, def_model = PROVIDER_DEFAULTS[prov]
        candidate_url = (base_url or def_url).strip().rstrip("/")
        resolved_url = validate_ai_base_url(candidate_url)
        resolved_model = (model or def_model).strip()[:80]
        if not re.fullmatch(r"[A-Za-z0-9._\-]+", resolved_model) or ".." in resolved_model:
            resolved_model = def_model
        return ResolvedAiConfig(
            provider=prov,
            base_url=resolved_url,
            model=resolved_model,
            api_key=req_key,
            source="request",
        )

    # Server-env credentials stay strictly locked to the server's configured provider & base URL
    def_url, def_model = PROVIDER_DEFAULTS[env_prov]
    env_url = _env_get("TIMELY_BASE_URL", "")
    env_model = _env_get("TIMELY_MODEL", "")
    resolved_url = validate_ai_base_url((env_url or def_url).strip().rstrip("/"))
    resolved_model = (env_model or def_model).strip()[:80]
    if not re.fullmatch(r"[A-Za-z0-9._\-]+", resolved_model) or ".." in resolved_model:
        resolved_model = def_model

    env_key = _env_get("TIMELY_API_KEY", "")
    if not env_key and env_prov == "openai_direct":
        env_key = _env_get("OPENAI_API_KEY", "")
    elif not env_key and env_prov == "google_direct":
        env_key = _env_get("GEMINI_API_KEY", "")

    if env_key:
        return ResolvedAiConfig(
            provider=env_prov,
            base_url=resolved_url,
            model=resolved_model,
            api_key=env_key,
            source="server_env",
        )

    return ResolvedAiConfig(
        provider=env_prov,
        base_url=resolved_url,
        model=resolved_model,
        api_key="",
        source="none",
    )


def _extract_json_object(raw_text: str) -> dict[str, Any]:
    text = raw_text.strip()
    if text.startswith("```"):
        text = re.sub(r"^```(?:json)?\s*", "", text)
        text = re.sub(r"\s*```$", "", text)
    try:
        parsed = json.loads(text)
        if isinstance(parsed, dict):
            return parsed
    except Exception:
        pass
    match = re.search(r"\{[\s\S]*\}", text)
    if match:
        try:
            parsed = json.loads(match.group(0))
            if isinstance(parsed, dict):
                return parsed
        except Exception:
            pass
    return {"raw_text": raw_text.strip()}


class _NoRedirectHandler(urllib.request.HTTPRedirectHandler):
    """Blocks HTTP 3xx redirects so outbound AI calls cannot bypass host allowlist checks."""

    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise urllib.error.HTTPError(req.full_url, code, "Redirects blocked", headers, fp)


_SAFE_OPENER = urllib.request.build_opener(_NoRedirectHandler())


def _http_post_json(
    url: str,
    headers: dict[str, str],
    payload: dict[str, Any],
    timeout: float = 18.0,
) -> dict[str, Any]:
    data = json.dumps(payload).encode("utf-8")
    req = urllib.request.Request(url, data=data, headers=headers, method="POST")
    try:
        with _SAFE_OPENER.open(req, timeout=timeout) as resp:
            body = resp.read(2 * 1024 * 1024).decode("utf-8", errors="replace")
            return json.loads(body)
    except urllib.error.HTTPError as e:
        raise RuntimeError(f"UPSTREAM_HTTP_{e.code}") from e
    except urllib.error.URLError as e:
        raise RuntimeError("UPSTREAM_NETWORK_ERROR") from e


def _invoke_sync(
    cfg: ResolvedAiConfig,
    *,
    system_prompt: str,
    user_prompt: str,
    image_base64: str | None = None,
    max_tokens: int = 380,
    temperature: float = 0.2,
    expect_json: bool = True,
) -> tuple[str, int]:
    if not cfg.api_key:
        raise RuntimeError("NO_API_KEY")

    t0 = time.perf_counter()

    if cfg.provider in ("timely_openai", "openai_direct"):
        url = f"{cfg.base_url}/chat/completions"
        if image_base64:
            user_content: Any = [
                {"type": "text", "text": user_prompt},
                {
                    "type": "image_url",
                    "image_url": {"url": f"data:image/png;base64,{image_base64}"},
                },
            ]
        else:
            user_content = user_prompt

        payload: dict[str, Any] = {
            "model": cfg.model,
            "messages": [
                {"role": "system", "content": system_prompt},
                {"role": "user", "content": user_content},
            ],
            "temperature": temperature,
            "max_tokens": max_tokens,
        }
        if expect_json:
            payload["response_format"] = {"type": "json_object"}

        headers = {
            "Content-Type": "application/json",
            "Authorization": f"Bearer {cfg.api_key}",
        }
        res = _http_post_json(url, headers, payload)
        choices = res.get("choices") or []
        if not choices:
            raise RuntimeError("EMPTY_AI_RESPONSE")
        text = str(choices[0].get("message", {}).get("content", "")).strip()
        latency_ms = int((time.perf_counter() - t0) * 1000)
        return text, latency_ms

    if cfg.provider in ("timely_google", "google_direct"):
        base = cfg.base_url
        if "/v1beta" in base:
            url = f"{base}/models/{cfg.model}:generateContent"
        else:
            url = f"{base}/v1beta/models/{cfg.model}:generateContent"
        parts: list[dict[str, Any]] = [{"text": f"{system_prompt}\n\n{user_prompt}"}]
        if image_base64:
            parts.append(
                {
                    "inline_data": {
                        "mime_type": "image/png",
                        "data": image_base64,
                    }
                }
            )
        gen_cfg: dict[str, Any] = {
            "temperature": temperature,
            "maxOutputTokens": max_tokens,
        }
        if expect_json:
            gen_cfg["responseMimeType"] = "application/json"

        payload = {
            "contents": [{"parts": parts}],
            "generationConfig": gen_cfg,
        }
        headers = {
            "Content-Type": "application/json",
            "x-goog-api-key": cfg.api_key,
        }
        res = _http_post_json(url, headers, payload)
        cands = res.get("candidates") or []
        if not cands:
            raise RuntimeError("EMPTY_AI_RESPONSE")
        res_parts = cands[0].get("content", {}).get("parts") or []
        text = "".join(str(p.get("text", "")) for p in res_parts).strip()
        latency_ms = int((time.perf_counter() - t0) * 1000)
        return text, latency_ms

    url = f"{cfg.base_url}/v1/messages"
    if image_base64:
        anth_content: Any = [
            {
                "type": "image",
                "source": {
                    "type": "base64",
                    "media_type": "image/png",
                    "data": image_base64,
                },
            },
            {"type": "text", "text": user_prompt},
        ]
    else:
        anth_content = user_prompt

    payload = {
        "model": cfg.model,
        "max_tokens": max_tokens,
        "temperature": temperature,
        "system": system_prompt,
        "messages": [{"role": "user", "content": anth_content}],
    }
    headers = {
        "Content-Type": "application/json",
        "x-api-key": cfg.api_key,
        "anthropic-version": "2023-06-01",
    }
    res = _http_post_json(url, headers, payload)
    blocks = res.get("content") or []
    text = "".join(
        str(b.get("text", "")) for b in blocks if b.get("type") == "text"
    ).strip()
    latency_ms = int((time.perf_counter() - t0) * 1000)
    return text, latency_ms


async def call_timely_json(
    cfg: ResolvedAiConfig,
    *,
    system_prompt: str,
    user_prompt: str,
    image_base64: str | None = None,
    max_tokens: int = 380,
    temperature: float = 0.2,
) -> tuple[dict[str, Any], int]:
    raw_text, latency_ms = await asyncio.to_thread(
        _invoke_sync,
        cfg,
        system_prompt=system_prompt,
        user_prompt=user_prompt,
        image_base64=image_base64,
        max_tokens=max_tokens,
        temperature=temperature,
        expect_json=True,
    )
    return _extract_json_object(raw_text), latency_ms


def format_safe_ai_error(exc: Exception) -> str:
    code = str(exc)
    if "401" in code or "403" in code:
        return "API 키 인증에 실패했습니다. 키와 허용 IP 설정을 확인해 주세요."
    if "404" in code:
        return "요청한 모델 또는 API 주소를 찾을 수 없습니다."
    if "429" in code:
        return "AI 호출 한도에 도달했습니다. 잠시 후 다시 시도해 주세요."
    if "UPSTREAM_NETWORK_ERROR" in code:
        return "AI 서버에 연결할 수 없습니다. 네트워크 상태를 확인해 주세요."
    if isinstance(exc, ValueError):
        return str(exc)
    return "AI 처리 중 일시적인 오류가 발생했습니다."


async def ping_timely(cfg: ResolvedAiConfig) -> dict[str, Any]:
    if not cfg.api_key:
        return {
            "ok": False,
            "provider": cfg.provider,
            "baseUrl": cfg.base_url,
            "model": cfg.model,
            "source": cfg.source,
            "message": "API 키가 설정되지 않았습니다. 설정 또는 backend/.env에 키를 입력해 주세요.",
        }
    try:
        _, latency_ms = await asyncio.to_thread(
            _invoke_sync,
            cfg,
            system_prompt="You are a concise health-check assistant. Reply with OK.",
            user_prompt='Reply strictly with JSON: {"status":"ok"}',
            max_tokens=32,
            temperature=0.0,
            expect_json=True,
        )
        return {
            "ok": True,
            "provider": cfg.provider,
            "baseUrl": cfg.base_url,
            "model": cfg.model,
            "source": cfg.source,
            "latencyMs": latency_ms,
            "message": f"AI 연결 성공 ({cfg.model} · {latency_ms}ms)",
        }
    except Exception as exc:
        return {
            "ok": False,
            "provider": cfg.provider,
            "baseUrl": cfg.base_url,
            "model": cfg.model,
            "source": cfg.source,
            "message": format_safe_ai_error(exc),
        }

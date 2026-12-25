"""
Padno FastAPI Backend — PDF Blank Parser, Safe Symbolic Math Grader, AI Proxy & Web Host.
Run locally:
  .venv\\Scripts\\python.exe -m uvicorn server:app --host 0.0.0.0 --port 8000
"""

from __future__ import annotations

import asyncio
import mimetypes
import os
from pathlib import Path
from typing import Any

from fastapi import FastAPI, File, Header, HTTPException, Query, Request, UploadFile
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, Field

from math_grader import grade_math_equivalence
from pdf_blank_parser import parse_pdf_bytes
from timely_ai_client import (
    call_timely_json,
    format_safe_ai_error,
    ping_timely,
    resolve_ai_config,
)

mimetypes.add_type("application/javascript", ".mjs")
mimetypes.add_type("application/wasm", ".wasm")

MAX_PDF_BYTES = 25 * 1024 * 1024       # 25 MB upload limit
MAX_IMAGE_B64_CHARS = 5_500_000        # ~4 MB image payload limit

app = FastAPI(
    title="Padno Backend API",
    version="1.0.0",
)

# Restrict CORS to configured origins or private LAN/localhost origins (no open wildcard)
_env_origins = [
    o.strip()
    for o in os.environ.get("PADNO_ALLOWED_ORIGINS", "").split(",")
    if o.strip()
]
if _env_origins:
    app.add_middleware(
        CORSMiddleware,
        allow_origins=_env_origins,
        allow_credentials=False,
        allow_methods=["GET", "POST", "OPTIONS"],
        allow_headers=["Content-Type", "X-Padno-AI-Key"],
    )
else:
    app.add_middleware(
        CORSMiddleware,
        allow_origin_regex=(
            r"^https?://(localhost|127\.0\.0\.1|10\.\d+\.\d+\.\d+|"
            r"192\.168\.\d+\.\d+|172\.(1[6-9]|2\d|3[0-1])\.\d+\.\d+)(:\d+)?$"
        ),
        allow_credentials=False,
        allow_methods=["GET", "POST", "OPTIONS"],
        allow_headers=["Content-Type", "X-Padno-AI-Key"],
    )


@app.middleware("http")
async def _security_and_cache_headers(request: Request, call_next):
    response = await call_next(request)
    response.headers["X-Content-Type-Options"] = "nosniff"
    response.headers["X-Frame-Options"] = "SAMEORIGIN"
    response.headers["Referrer-Policy"] = "no-referrer"
    response.headers["Permissions-Policy"] = "geolocation=(), payment=()"

    path = request.url.path
    if path == "/" or path.endswith((".html", ".js", ".mjs", ".wasm", ".json")):
        response.headers["Cache-Control"] = "no-cache, no-store, must-revalidate"
    return response


class GradeMathRequest(BaseModel):
    studentInput: str = Field(max_length=240)
    expectedFormula: str = Field(max_length=240)


class AiBaseRequest(BaseModel):
    provider: str | None = Field(default=None, max_length=40)
    baseUrl: str | None = Field(default=None, max_length=240)
    model: str | None = Field(default=None, max_length=80)


class RecognizeInkRequest(AiBaseRequest):
    imageBase64: str = Field(max_length=MAX_IMAGE_B64_CHARS)
    slideContext: str = Field(default="", max_length=2000)
    localHint: str = Field(default="", max_length=400)


class InlineCopilotRequest(AiBaseRequest):
    transcriptChunk: str = Field(default="", max_length=1500)
    slideContext: str = Field(default="", max_length=2000)
    existingNotes: str = Field(default="", max_length=1000)
    matchedSlotLabel: str = Field(default="", max_length=120)
    userPaused: bool = True
    inkCropBase64: str | None = Field(default=None, max_length=MAX_IMAGE_B64_CHARS)


class PaperThemeRequest(AiBaseRequest):
    prompt: str = Field(min_length=1, max_length=240)


@app.get("/health")
def health() -> dict[str, Any]:
    cfg = resolve_ai_config()
    return {
        "status": "ok",
        "service": "padno",
        "aiConfiguredOnServer": bool(cfg.api_key),
        "aiProvider": cfg.provider,
        "aiModel": cfg.model,
    }


@app.get("/api/ai/status")
def api_ai_status() -> dict[str, Any]:
    cfg = resolve_ai_config()
    return {
        "configuredOnServer": bool(cfg.api_key),
        "provider": cfg.provider,
        "baseUrl": cfg.base_url,
        "model": cfg.model,
        "source": cfg.source,
    }


@app.post("/api/ai/test")
async def api_ai_test(
    req: AiBaseRequest,
    x_padno_ai_key: str | None = Header(default=None),
) -> dict[str, Any]:
    try:
        cfg = resolve_ai_config(
            provider=req.provider,
            base_url=req.baseUrl,
            model=req.model,
            request_api_key=(x_padno_ai_key or "").strip() or None,
        )
    except ValueError as exc:
        return {"ok": False, "message": str(exc)}
    return await ping_timely(cfg)


@app.post("/api/ai/recognize-ink")
async def api_recognize_ink(
    req: RecognizeInkRequest,
    x_padno_ai_key: str | None = Header(default=None),
) -> dict[str, Any]:
    try:
        cfg = resolve_ai_config(
            provider=req.provider,
            base_url=req.baseUrl,
            model=req.model,
            request_api_key=(x_padno_ai_key or "").strip() or None,
        )
    except ValueError as exc:
        return {"ok": False, "usedLiveAi": False, "error": str(exc)}

    if not cfg.api_key:
        return {
            "ok": False,
            "usedLiveAi": False,
            "error": "NO_API_KEY",
            "message": "AI 키 미설정 (온디바이스 인식으로 동작)",
        }

    system_prompt = (
        "당신은 대학생 필기(한글·영어·공학 수식·그리스 문자) Vision OCR 및 학습 보조 엔진입니다. "
        "첨부된 손글씨 이미지를 정확히 판독하고, JSON 객체만 반환하세요."
    )
    user_prompt = (
        f"[현재 강의안 문맥]\n{req.slideContext[:800] if req.slideContext else '자유 필기 노트'}\n\n"
        f"[로컬 추정 힌트]\n{req.localHint[:200]}\n\n"
        "반드시 아래 키를 가진 JSON 객체만 반환하세요:\n"
        '{"recognizedText":"판독된 전체 한글/영문/수식 문장","latexFormula":"수식이 있으면 LaTeX 또는 빈문자열",'
        '"language":"ko|en|math|mixed","confidence":0.95,'
        '"correctionHint":"부호·단위·공식 오류가 보이면 짧은 교정 힌트, 없으면 빈문자열",'
        '"nextStepSuggestion":"바로 옆에 반투명으로 이어 써주면 좋은 핵심 보충 1줄 또는 빈문자열"}'
    )
    try:
        parsed, latency_ms = await call_timely_json(
            cfg,
            system_prompt=system_prompt,
            user_prompt=user_prompt,
            image_base64=req.imageBase64,
            max_tokens=360,
            temperature=0.1,
        )
        return {
            "ok": True,
            "usedLiveAi": True,
            "provider": cfg.provider,
            "model": cfg.model,
            "latencyMs": latency_ms,
            "recognizedText": str(
                parsed.get("recognizedText") or parsed.get("raw_text") or ""
            ).strip(),
            "latexFormula": str(parsed.get("latexFormula") or "").strip(),
            "language": str(parsed.get("language") or "mixed"),
            "confidence": float(parsed.get("confidence") or 0.92),
            "correctionHint": str(parsed.get("correctionHint") or "").strip(),
            "nextStepSuggestion": str(parsed.get("nextStepSuggestion") or "").strip(),
        }
    except Exception as exc:
        return {
            "ok": False,
            "usedLiveAi": False,
            "provider": cfg.provider,
            "model": cfg.model,
            "error": format_safe_ai_error(exc),
        }


@app.post("/api/ai/inline-copilot")
async def api_inline_copilot(
    req: InlineCopilotRequest,
    x_padno_ai_key: str | None = Header(default=None),
) -> dict[str, Any]:
    try:
        cfg = resolve_ai_config(
            provider=req.provider,
            base_url=req.baseUrl,
            model=req.model,
            request_api_key=(x_padno_ai_key or "").strip() or None,
        )
    except ValueError as exc:
        return {"ok": False, "usedLiveAi": False, "error": str(exc)}

    if not cfg.api_key:
        return {"ok": False, "usedLiveAi": False, "error": "NO_API_KEY"}

    system_prompt = (
        "당신은 대학 강의 실시간 인라인 필기 보조(Padno)입니다. "
        "교수님 발언, 현재 슬라이드, 학생의 최근 손글씨 이미지를 보고 "
        "방해되지 않게 꼭 필요할 때만 간결한 손글씨 보충(1~2줄)을 JSON으로 결정하세요.\n"
        "가능한 decision: WAIT | FILL_BLANK | COMPLETE_AT_CURSOR | ANNOTATE_SLIDE | FLAG_EXAM | CAPTURE_BOARD_HINT"
    )
    user_prompt = (
        f"[현재 슬라이드]\n{req.slideContext[:1000] if req.slideContext else '자유 노트'}\n\n"
        f"[매칭된 빈칸 슬롯]: {req.matchedSlotLabel or '없음'}\n"
        f"[이미 적힌 메모]: {req.existingNotes[:400] or '없음'}\n"
        f"[학생 필기 멈춤 여부]: {req.userPaused}\n"
        f"[최근 교수님 발화]: {req.transcriptChunk or '(발화 없음 — 방금 쓴 손글씨 보충 판단)'}\n\n"
        "반드시 JSON만 반환하세요:\n"
        '{"decision":"WAIT|FILL_BLANK|COMPLETE_AT_CURSOR|ANNOTATE_SLIDE|FLAG_EXAM|CAPTURE_BOARD_HINT",'
        '"ghost_text":"내 필기 바로 옆에 반투명으로 띄울 간결한 1~2줄 노트/수식 (WAIT면 빈문자열)",'
        '"rationale":"판단 근거 1줄","is_exam_critical":false,"board_hint":""}'
    )
    try:
        parsed, latency_ms = await call_timely_json(
            cfg,
            system_prompt=system_prompt,
            user_prompt=user_prompt,
            image_base64=req.inkCropBase64,
            max_tokens=300,
            temperature=0.2,
        )
        return {
            "ok": True,
            "usedLiveAi": True,
            "provider": cfg.provider,
            "model": cfg.model,
            "latencyMs": latency_ms,
            "decision": str(parsed.get("decision") or "WAIT").upper(),
            "ghost_text": str(parsed.get("ghost_text") or "").strip(),
            "rationale": str(parsed.get("rationale") or "AI 실시간 판단").strip(),
            "is_exam_critical": bool(parsed.get("is_exam_critical", False)),
            "board_hint": str(parsed.get("board_hint") or "").strip(),
        }
    except Exception as exc:
        return {
            "ok": False,
            "usedLiveAi": False,
            "provider": cfg.provider,
            "model": cfg.model,
            "error": format_safe_ai_error(exc),
        }


@app.post("/api/ai/paper-theme")
async def api_paper_theme(
    req: PaperThemeRequest,
    x_padno_ai_key: str | None = Header(default=None),
) -> dict[str, Any]:
    try:
        cfg = resolve_ai_config(
            provider=req.provider,
            base_url=req.baseUrl,
            model=req.model,
            request_api_key=(x_padno_ai_key or "").strip() or None,
        )
    except ValueError as exc:
        return {"ok": False, "usedLiveAi": False, "error": str(exc)}

    if not cfg.api_key:
        return {"ok": False, "usedLiveAi": False, "error": "NO_API_KEY"}

    system_prompt = (
        "You are a digital stationery paper color designer. "
        "Synthesize an eye-comfortable, high-legibility tablet note paper theme in strict JSON."
    )
    user_prompt = (
        f'Design a paper theme for user prompt: "{req.prompt}". '
        "Return ONLY JSON with keys: name (Korean <=14 chars), subtitle (Korean <=24 chars), "
        "paperHex (#RRGGBB), lineHex (#RRGGBB), accentHex (#RRGGBB), inkHex (#RRGGBB), "
        "pattern (one of: blank, ruled, grid, dotGrid, cornell, isometric, mangaManuscript), "
        "grain (0.0..0.6), isDark (boolean)."
    )
    try:
        parsed, latency_ms = await call_timely_json(
            cfg,
            system_prompt=system_prompt,
            user_prompt=user_prompt,
            max_tokens=240,
            temperature=0.4,
        )
        return {
            "ok": True,
            "usedLiveAi": True,
            "provider": cfg.provider,
            "model": cfg.model,
            "latencyMs": latency_ms,
            "theme": parsed,
        }
    except Exception as exc:
        return {
            "ok": False,
            "usedLiveAi": False,
            "error": format_safe_ai_error(exc),
        }


@app.post("/api/parse-pdf")
async def api_parse_pdf(
    file: UploadFile = File(...),
    max_pages: int = Query(default=25, ge=1, le=80),
    include_rasters: bool = Query(default=True),
) -> dict[str, Any]:
    chunks: list[bytes] = []
    total = 0
    while True:
        chunk = await file.read(1024 * 1024)
        if not chunk:
            break
        total += len(chunk)
        if total > MAX_PDF_BYTES:
            raise HTTPException(
                status_code=413,
                detail="PDF 파일 크기는 최대 25MB까지 지원합니다.",
            )
        chunks.append(chunk)

    raw = b"".join(chunks)
    if len(raw) < 5 or not raw[:5].startswith(b"%PDF-"):
        raise HTTPException(
            status_code=400,
            detail="올바른 PDF 파일 형식이 아닙니다.",
        )

    try:
        result = await asyncio.to_thread(
            parse_pdf_bytes,
            raw,
            max_pages=max_pages,
            include_rasters=include_rasters,
        )
    except Exception as exc:
        raise HTTPException(
            status_code=422,
            detail="PDF 문서를 분석할 수 없습니다.",
        ) from exc

    safe_name = Path(file.filename or "lecture.pdf").name[:120]
    result["fileName"] = safe_name
    return result


@app.post("/api/grade-math")
def api_grade_math(req: GradeMathRequest) -> dict[str, Any]:
    return grade_math_equivalence(req.studentInput, req.expectedFormula)


_PWA_DIR = Path(__file__).resolve().parent.parent / "build" / "web"
if (_PWA_DIR / "index.html").exists():
    app.mount("/", StaticFiles(directory=str(_PWA_DIR), html=True), name="padno_web")

import json
import re
from typing import Any

import httpx

from app.core.config import Settings

PROMPT_VERSION = "netra-draft-v1"

SYSTEM_PROMPT = (
    "Anda adalah asisten penyusun draf materi edukasi kebencanaan untuk NETRA SIAGA. "
    "Gunakan HANYA JSON fakta resmi dan teks SOP yang diberikan. "
    "Dilarang mengarang tanggal kejadian, magnitudo, status gunung api, level KRB, rute evakuasi, atau status shelter. "
    "Dilarang membuat prediksi bencana atau mengganti rekomendasi resmi PVMBG. "
    "Jika suatu data kosong atau null, tulis 'data tidak tersedia'. "
    "Jangan pernah menyatakan suatu lokasi aman. "
    "Tulis draf singkat dalam Bahasa Indonesia sederhana dan cantumkan referensi sumber."
)

FORBIDDEN_CLAIM_PATTERNS = [
    r"\bdiprediksi\s+akan\s+meletus\b",
    r"\bpasti\s+aman\b",
    r"\bjaminan\s+aman\b",
    r"\bkanal\s+peringatan\s+resmi\s+pvmbg\b",
    r"\bsiap\s+evakuasi\s+100%\b",
]


def _extract_numbers(text: str) -> set[str]:
    return set(re.findall(r"\b\d+(?:[.,]\d+)?\b", text))


def validate_generated_draft(
    *,
    output_text: str,
    magma_payload: dict[str, Any],
    approved_sop_text: str,
    source_refs: list[dict[str, Any]],
) -> list[str]:
    """Flags unsupported numbers or prohibited safety/prediction claims before human review."""
    warnings: list[str] = []
    lower = output_text.lower()
    for pat in FORBIDDEN_CLAIM_PATTERNS:
        if re.search(pat, lower):
            warnings.append(f"Detected prohibited claim matching pattern: {pat}")

    context_blob = json.dumps(
        {"magma": magma_payload, "sop": approved_sop_text, "refs": source_refs},
        ensure_ascii=False,
    )
    allowed_numbers = _extract_numbers(context_blob)
    output_numbers = _extract_numbers(output_text)
    unsupported_numbers = sorted(output_numbers - allowed_numbers)
    if unsupported_numbers:
        warnings.append(
            f"Unsupported numeric tokens not present in supplied sources: {', '.join(unsupported_numbers[:10])}"
        )
    return warnings


def _deterministic_template_draft(
    *,
    draft_type: str,
    hazard_context: str,
    magma_payload: dict[str, Any],
    approved_sop_text: str,
    source_refs: list[dict[str, Any]],
) -> str:
    ref_labels = ", ".join(
        str(r.get("title") or r.get("id") or "Sumber resmi") for r in source_refs
    )
    if not magma_payload:
        fact_line = "Ringkasan fakta MAGMA: data tidak tersedia."
    else:
        fact_pairs = [
            f"{k}: {v if v is not None else 'data tidak tersedia'}"
            for k, v in list(magma_payload.items())[:8]
        ]
        fact_line = "Fakta sumber: " + "; ".join(fact_pairs) + "."

    sop_excerpt = approved_sop_text.strip()[:400]
    return (
        f"[DRAF BELUM DIPUBLIKASI - {draft_type} | Konteks: {hazard_context}]\n"
        f"{fact_line}\n"
        f"Inti SOP rujukan: {sop_excerpt}\n"
        f"Referensi: {ref_labels}. "
        f"Catatan: NETRA SIAGA bukan kanal peringatan resmi PVMBG dan draf ini wajib ditinjau instruktur."
    )


async def generate_content_draft(
    *,
    settings: Settings,
    draft_type: str,
    hazard_context: str,
    magma_payload: dict[str, Any],
    approved_sop_text: str,
    source_refs: list[dict[str, Any]],
) -> tuple[str, str, list[str]]:
    """Generates a draft via local llama.cpp when enabled, or deterministic template fallback when disabled."""
    if not settings.ai_enabled:
        text = _deterministic_template_draft(
            draft_type=draft_type,
            hazard_context=hazard_context,
            magma_payload=magma_payload,
            approved_sop_text=approved_sop_text,
            source_refs=source_refs,
        )
        warnings = validate_generated_draft(
            output_text=text,
            magma_payload=magma_payload,
            approved_sop_text=approved_sop_text,
            source_refs=source_refs,
        )
        return text, "deterministic-template-fallback", warnings

    user_content = json.dumps(
        {
            "draft_type": draft_type,
            "hazard_context": hazard_context,
            "magma_facts": magma_payload,
            "approved_sop_text": approved_sop_text,
            "source_refs": source_refs,
        },
        ensure_ascii=False,
    )
    try:
        async with httpx.AsyncClient(timeout=settings.ai_timeout_seconds) as client:
            resp = await client.post(
                f"{settings.ai_base_url.rstrip('/')}/v1/chat/completions",
                json={
                    "model": settings.ai_model_name,
                    "temperature": 0.1,
                    "max_tokens": 320,
                    "messages": [
                        {"role": "system", "content": SYSTEM_PROMPT},
                        {"role": "user", "content": user_content},
                    ],
                },
            )
            resp.raise_for_status()
            data = resp.json()
            text = (data["choices"][0]["message"]["content"] or "").strip()
            model_used = settings.ai_model_name
    except Exception:
        # AI unavailability must never break backend functionality; degrade cleanly to template.
        text = _deterministic_template_draft(
            draft_type=draft_type,
            hazard_context=hazard_context,
            magma_payload=magma_payload,
            approved_sop_text=approved_sop_text,
            source_refs=source_refs,
        )
        model_used = "deterministic-template-fallback"

    warnings = validate_generated_draft(
        output_text=text,
        magma_payload=magma_payload,
        approved_sop_text=approved_sop_text,
        source_refs=source_refs,
    )
    return text, model_used, warnings

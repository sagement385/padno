"""
Automated verification test for SkyNote's PyMuPDF Blank-Slot Parser & SymPy Grader.
Synthesizes a 3-page Applied Thermodynamics PDF matching real professor patterns:
  Page 1: Fill-in-the-blank horizontal underline primitives (`_______`)
  Page 2: Equation derivation whitespace gaps below `reduces to:` and `(1)`
  Page 3: Blank worked-example solution slide
"""

import pymupdf as fitz
from math_grader import grade_math_equivalence
from pdf_blank_parser import parse_pdf_bytes


def build_synthetic_thermo_pdf() -> bytes:
    doc = fitz.open()

    # Page 1: Moist Air Properties (Underline Blanks)
    p1 = doc.new_page(width=720, height=540)
    p1.insert_text((220, 56), "Moist Air Properties", fontsize=24)
    p1.draw_line((215, 62), (465, 62), width=2.0)  # title underline (should be ignored!)
    p1.insert_text((60, 140), "In typical HVAC processes,", fontsize=16)
    p1.draw_line((260, 144), (440, 144), width=1.4)  # real blank underline #1!
    p1.insert_text((450, 140), "is added or removed.", fontsize=16)
    p1.insert_text((60, 210), "Only the mass flow rate of", fontsize=16)
    p1.draw_line((265, 214), (425, 214), width=1.4)  # real blank underline #2!
    p1.insert_text((435, 210), "changes.", fontsize=16)
    p1.insert_text((60, 280), "Air and water vapor are a mixture of _______________.", fontsize=16)  # text blank #3!

    # Page 2: Dehumidification (Equation Derivation Gaps)
    p2 = doc.new_page(width=720, height=540)
    p2.insert_text((240, 56), "Dehumidification", fontsize=24)
    p2.insert_text((56, 130), "Energy rate balance reduces to:", fontsize=17)
    # 120pt intentional blank gap between y=136 and y=260!
    p2.insert_text((56, 275), "Solving for condensate mass flow rate (1):", fontsize=17)
    # 130pt intentional blank gap between y=281 and y=420!
    p2.insert_text((56, 440), "Since heat leaves moist air, Q_cv / m_a is negative.", fontsize=16)

    # Page 3: Blank Worked Example Slide
    p3 = doc.new_page(width=720, height=540)
    p3.insert_text((190, 58), "Heating Moist Air in a Duct", fontsize=24)

    return doc.tobytes()


def main() -> None:
    pdf_bytes = build_synthetic_thermo_pdf()
    parsed = parse_pdf_bytes(pdf_bytes, include_rasters=False)

    assert parsed["totalPages"] == 3, f"Expected 3 pages, got {parsed['totalPages']}"
    p1_slots = parsed["pages"][0]["blankSlots"]
    p2_slots = parsed["pages"][1]["blankSlots"]
    p3_slots = parsed["pages"][2]["blankSlots"]

    print(f"Page 1 slots ({len(p1_slots)}): {[s['kind'] for s in p1_slots]}")
    print(f"Page 2 slots ({len(p2_slots)}): {[s['kind'] for s in p2_slots]}")
    print(f"Page 3 slots ({len(p3_slots)}): {[s['kind'] for s in p3_slots]}")
    print(f"Extracted Glossary: {parsed['glossary'][:12]}")

    assert len(p1_slots) == 3 and all(s["kind"] == "underlineBlank" for s in p1_slots), \
        f"Expected 3 underline blanks on page 1, got {p1_slots}"
    assert len(p2_slots) >= 2 and all(s["kind"] == "equationGap" for s in p2_slots), \
        f"Expected >=2 equation gaps on page 2, got {p2_slots}"
    assert len(p3_slots) == 1 and p3_slots[0]["kind"] == "workedExample", \
        f"Expected 1 workedExample slot on page 3, got {p3_slots}"

    # Verify SymPy symbolic equivalence grading
    g1 = grade_math_equivalence("ω = 0.622 * p_v / (-p_v + p)", "ω = 0.622 * p_v / (p - p_v)")
    print("SymPy Test 1 (algebraic reorder):", g1)
    assert g1["isEquivalent"] is True

    g2 = grade_math_equivalence("18.015/28.97 * p_v / (p - p_v)", "0.622 * p_v / (p - p_v)")
    print("SymPy Test 2 (molar ratio approx):", g2)
    assert g2["isEquivalent"] is True

    g3 = grade_math_equivalence("0.622 * p_v / (p + p_v)", "0.622 * p_v / (p - p_v)")
    print("SymPy Test 3 (wrong sign):", g3)
    assert g3["isEquivalent"] is False

    print("ALL_BACKEND_TESTS_PASSED=OK")


if __name__ == "__main__":
    main()

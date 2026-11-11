"""Apply KHDA codes (with fuzzy matching) to the output of a Dubai Govt report query.

The report queries return plain Digii values in the coded columns (e.g. 'Indian', 'Undergraduate'). For each
value this script uses the confirmed mapping, else exact / normalised / prefix / fuzzy matching (see KHDA matcher),
else the column default, and writes:

    <output>        the report data with KHDA codes
    review sheet    each Digii value that was guessed or not matched, with the closest KHDA entries - confirm them
                    into khda_sync.digii_code_map so they map exactly next time
                    (sheet "Review" for .xlsx, <output>_review.csv for .csv)

Inputs are files (.csv or .xlsx), no database connection:
    query data           the report query's export
    KHDA lists           SELECT list_name, code, label FROM khda_sync.master_value
    confirmed mappings   SELECT kind, digii_id, digii_label, khda_code FROM khda_sync.digii_code_map
                         WHERE tenant_id = '<KHDA tenant, e.g. 689>' AND khda_code IS NOT NULL      (optional)

Usage: set the paths below and run `python apply_khda_codes.py`, or override them on the command line:
    python apply_khda_codes.py enrollment.csv enrollment_khda.csv --master master_value.csv --confirmed digii_code_map.csv
    python apply_khda_codes.py graduates.xlsx out.xlsx --master master_value.csv --strict     # no guesses
The report is detected from the input's columns; --report graduates (or REPORT below) forces it.
"""

from __future__ import annotations

import argparse
import csv
import re
import sys
import unicodedata
from dataclasses import dataclass, field
from decimal import Decimal, InvalidOperation
from difflib import SequenceMatcher
from pathlib import Path
from typing import Dict, Iterable, List, Mapping, Optional, Sequence, Tuple

# ---------------------------------------------------------------------- settings
REPORT         = None                                                   # None = detect from the columns, or a REPORTS key
INPUT_PATH     = r"C:\Users\suraj\OneDrive\Desktop\query_output.csv"    # query export (.csv / .xlsx)
MASTER_PATH    = r"C:\Users\suraj\OneDrive\Desktop\master_value.csv"    # khda_sync.master_value: list_name, code, label
CONFIRMED_PATH = r"C:\Users\suraj\OneDrive\Desktop\digii_code_map.csv"  # confirmed digii_code_map rows of one tenant
                                                                        #   (kind, digii_id, digii_label, khda_code); None = none
OUTPUT_PATH    = r"C:\Users\suraj\OneDrive\Desktop\report_khda.csv"     # result (.csv / .xlsx)
STRICT         = False                                                  # True: do not apply prefix / fuzzy guesses

# digii_code_map kinds whose KHDA list has another name. 'degree' rows are keyed by programme_types.id, which the
# queries do not return, so they are matched by digii_label (the programme type name) instead.
KIND_TO_LIST = {"degree": "degreeorprogramlevel", "specialisation": "areaofspecialization"}
_TENANT = "_"                                # the confirmed export holds one tenant

# Coded columns per report (headers = the query's column aliases). Each column:
#   "list"             KHDA list name
#   "default"          code when nothing matched
#   "blank"            code when the cell is empty (default: same as "default")
#   "fuzzy"            False = exact / normalised matching only
#   "fuzzy_threshold"  minimum similarity for a fuzzy (typo) match, default 0.88
#   "prefix_min_ratio" minimum overlap for a prefix match ('Indian' -> India = 0.83), default 0.75
#   "aliases"          {Digii value: code} synonyms for this column
#   "other_column"     column that keeps the Digii value when no code is found
_NATIONALITY = {"list": "country", "default": "UN", "blank": "NS", "fuzzy_threshold": 0.70}
REPORTS = {
    "applicants_basic_details": {
        "columns": {
            "Degrees / Program Levels": {"list": "degreeorprogramlevel", "default": "UD"},
            "Area of Specialization":   {"list": "areaofspecialization", "default": "99"},
        },
        # the query returns one row per Digii value; rows that end up with the same codes are summed
        "aggregate": {
            "keys": ["Institution Code", "Institution Name", "Academic Period",
                     "Degrees / Program Levels", "Area of Specialization"],
            "sum":  ["Number of Applicants", "Number of Admissions Offered", "Number of New Enrollments"],
            "max":  ["Last Updated"],
        },
    },
    "employee_basic_details": {
        "columns": {
            "Nationality":       _NATIONALITY,
            "Campus":            {"list": "campus", "default": None},
            "Qualification":     {"list": "degreeorprogramlevel", "default": "UD"},
            "Position Title":    {"list": "staffposition", "default": "OTH", "other_column": "Position Title Other"},
            "Employment Status": {"list": "employmentstatus", "default": "OT"},
        },
    },
    "employee_workload": {
        "columns": {
            # the query falls back to A / B / D (faculty full-time / part-time / administrator) when no category is set
            "Employee Category": {"list": "facultycategory", "default": "A"},
            "Full or Part Time": {"list": "fullparttime", "default": "FT"},
            "Employee position": {"list": "staffposition", "default": "OTH"},
        },
    },
    "institute_employers": {
        "columns": {
            # Digii industry / company type, e.g. 'IT Industry', 'NGO'; unmatched -> 19 (OTHER)
            "Industry":         {"list": "employmentindustry", "default": "19", "blank": None},
            # Sector / Location_* are not captured yet (the query returns NULL); coded once they are
            "Sector":           {"list": "employmentsector", "default": None},
            "Location_Country": {"list": "country", "default": None},
            "Location_Emirate": {"list": "emirates", "default": None},
        },
    },
    "graduates": {
        "columns": {
            "Marital Status Code": {"list": "maritalstatus", "default": "U"},
            "Nationality":         _NATIONALITY,
            "Graduate Degree":     {"list": "degreeorprogramlevel", "default": "UD"},
        },
    },
    "student_attrition": {
        "columns": {
            "Nationality":                _NATIONALITY,
            "Student Level (Level Code)": {"list": "studentlevel", "default": None},
            "Attrition Category":         {"list": "leavercategory", "default": None},
        },
    },
    "student_enrollment": {
        "columns": {
            "Marital Status":                         {"list": "maritalstatus", "default": "U"},
            "Nationality":                            _NATIONALITY,
            "Student Degree (Degree Code)":           {"list": "degreeorprogramlevel", "default": "UD"},
            "Employment Status":                      {"list": "studemploymentstatus", "default": None},
            "Employment Sector":                      {"list": "employmentsector", "default": None},
            # the query returns IELTS / TOEFL; the TOEFL variant (CBT / IBT / paper) is not captured -> OTHER
            "Language Test Proficiency Exam":         {"list": "acadproficiencytest", "default": "30", "blank": None,
                                                       "aliases": {"IELTS": "11"}},
            "High School System":                     {"list": "highschoolsystem", "default": "OT", "blank": None},
            # the query turns the year of passing YYYY into the academic year code (YYYY-1)YY; kept if in the list
            "High School Completion Year":            {"list": "academicyear", "default": None, "fuzzy": False},
            "12th Grade stream (Stream Code)":        {"list": "12thgradestream", "default": "NA"},
            "Last Completed Higher Education Degree": {"list": "degreeorprogramlevel", "default": "UD", "blank": None},
            "Last Completed Higher Education Year":   {"list": "academicyear", "default": None, "fuzzy": False},
        },
    },
    "student_internship": {
        "columns": {
            "Internship Industry":         {"list": "employmentindustry", "default": None},
            "Internship Sector":           {"list": "employmentsector", "default": None},
            "National/Out/Country/Online": _NATIONALITY,
        },
    },
    "student_scholarship": {
        "columns": {
            "Scholarship Type":          {"list": "scholarshiptype", "default": "OT"},
            "Scholarship Provider Type": {"list": "scprovidertype", "default": "OT"},
            "Nationality":               _NATIONALITY,
        },
    },
    "education_background": {
        "columns": {
            "High School Country":                      _NATIONALITY,
            "Last Higher Education Institution Country": _NATIONALITY,
            "Employee Qualification Country":           _NATIONALITY,
        },
    },
    "person_profile": {
        "columns": {
            "Nationality":           _NATIONALITY,
            "Nationality of Mother": _NATIONALITY,
        },
    },
    "graduate_licensure": {
        "columns": {
            "Graduate Level (Level Code)": {"list": "studentlevel", "default": None },
            "Graduate Degree (Degree Code)": {"list": "degreeorprogramlevel", "default": "UD"},
            "Graduate Program (Program Code)": {"list": "degreeorprogramlevel", "default": "UD"}
        },
    },
    "institute_overview": {
        "columns": {
            "Institution Type": {"list": "institutiontype", "default": "OT" }
        },
    },
    "courses_report": {
        "columns": {
            "Course Degree": {"list": "degreeorprogramlevel", "default": "UD"}
        },
    },
    # position is free text in Regulatory settings; the KHDA labels combine titles ("President/CEO/Chancellor"),
    # so the single titles and short forms are given as aliases. Unmatched positions -> review sheet.
    "institute_leadership_contact": {
        "columns": {
            "Executive position": {"list": "governancepositions", "default": None, "aliases": {
                "President": "PR", "CEO": "PR", "Chief Executive Officer": "PR", "Chancellor": "PR",
                "BOT": "BOT", "Trustee": "BOT", "Board of Trustees": "BOT", "Board of Trustees Member": "BOT",
                "BOT Chair": "BOTC", "Chair of the Board of Trustees": "BOTC", "Board of Trustees Chair": "BOTC",
                "Chairman of the Board of Trustees": "BOTC",
                "BOG": "BOG", "Governor": "BOG", "Board of Governors": "BOG", "Board of Governors Member": "BOG",
                "BOG Chair": "BOGC", "Chair of the Board of Governors": "BOGC", "Board of Governors Chair": "BOGC",
                "Chairman of the Board of Governors": "BOGC",
            }},
        },
    },
    # The KHDA labels of these lists are "<name>: <description>", so the Digii MOU Management dropdown options
    # (and the KHDA short names) are given as aliases. Options with no clear code are left out -> review sheet.
    "institute_partnerships": {
        "columns": {
            "Partner Type": {"list": "partnertype", "default": None, "aliases": {
                "Corporate / Private": "CP", "Government": "GA", "Academic Institution": "EI",
                "NGO / Non-profit": "NO", "Industry Body": "PA",
                "Country": "CC", "Cultural Institution": "CI", "Community Organization": "CO",
                "Corporation/Industry Partner": "CP", "Educational Institution": "EI",
                "Foundation or Philanthropic Organization": "FP", "Government Agency": "GA",
                "Healthcare Organization": "HC", "Nonprofit Organization": "NO", "Professional Association": "PA",
                "Research Center/Institution": "RC", "Technology Provider": "TP",
            }},
            # KHDA uses the Event Category list for the partnership category
            "Partnership Category": {"list": "eventcategory", "default": None, "aliases": {
                "Academic": "AC", "Research": "RI", "Industry & Employment": "IN", "Community Engagement": "CE",
                "Innovation & Entrepreneurship": "RI",
                "Community Engagement and Outreach": "CE", "Health and Wellness": "HW",
                "Industry and Career Connections": "IN", "Professional Development": "PD",
                "Research and Innovation": "RI",
            }},
            "Partnership Type": {"list": "partnershiptype", "default": None, "aliases": {
                "Research Collaboration": "RC", "Internship / Placement": "SI", "Joint Academic Programme": "JP",
                "Student / Faculty Exchange": "IE", "Training & CPD": "TD",
                "Curriculum Development": "CD", "Environmental and Sustainability Initiatives": "ES",
                "Facilities and Resource Sharing": "FR", "Grants": "GR",
                "Health and Wellness Programs (including sports)": "HW",
                "International Exchange and Global Collaboration": "IE", "Innovation and Entrepreneurship": "IN",
                "Joint Academic Program": "JP", "Public Policy": "PP", "Scholarships": "SC",
                "Sponsorship and Funding Support": "SF", "Student Internship and Placement": "SI",
                "Training and Development": "TD",
            }},
            # unmatched -> 19 (OTHER), as in institute_employers
            "Partner Industry": {"list": "employmentindustry", "default": "19", "blank": None, "aliases": {
                "Oil & Gas / Energy": "2", "Technology & IT": "10", "Finance & Banking": "11", "Healthcare": "17",
                "Manufacturing": "3", "Construction & Real Estate": "6", "Hospitality & Tourism": "9",
            }},
            "Country": _NATIONALITY,
            # MOA / LOI / NDA have no KHDA code yet -> review sheet
            "Agreement type": {"list": "agreementtype", "default": None, "aliases": {
                "MOU — Memorandum of Understanding": "MOU", "Memorandum of Understanding": "MOU",
                "Memorandum of Understanding (MOU)": "MOU", "Service Contract": "CRT", "Contract": "CRT",
            }},
            "Area of Specialization": {"list": "areaofspecialization", "default": "99", "aliases": {
                "Computer Science": "11", "Computer Engineering": "14", "Civil Engineering": "14",
                "Business Administration": "52", "Health Professions": "51", "Biology": "26",
                "Fine & Studio Arts": "50",
            }},
        },
    },
}

REVIEW_HEADER = ["Column", "Digii value", "Rows", "Code applied", "Method", "Score", "Closest KHDA entries"]
GUESS_METHODS = ("prefix", "fuzzy")


# ---------------------------------------------------------------------- KHDA matcher
#
# Lookup order, first hit wins:
#
#     1. confirmed  digii_code_map row for the tenant (kind = list name, khda_code set) whose code exists in the list
#     2. alias      extra value -> code pairs supplied by the caller (synonyms such as "Unmarried" -> "S")
#     3. exact      value equals a label or code, ignoring case, accents and surrounding whitespace
#     4. normalized value equals a label or code after keeping only letters and digits
#                   ("Engineering" = "Engineering.", "Full-Time" = "Full time")
#     5. prefix     one normalized string starts with the other, the shorter is at least `prefix_min_ratio` of the
#                   longer and exactly one entry qualifies ("Indian" -> "India"; "american" is NOT taken as
#                   "American Samoa" because the overlap is too short)
#     6. fuzzy      difflib similarity of the normalized strings >= `fuzzy_threshold` and ahead of the runner-up
#                   by `fuzzy_margin` (typos such as "Morocco" -> "Morrocco"); never an entry contained in the value
#                   or the other way round ("Unmarried" is not "Married")
#
# Steps 1-4 are reliable (`Match.auto_accept` is True). Steps 5-6 are guesses: store them as suggested_code with
# `Match.score` as suggestion_score and let a person confirm them, rather than sending them to KHDA directly.
#

RELIABLE_METHODS = frozenset({"confirmed", "alias", "exact", "normalized"})
_NON_ALNUM = re.compile(r"[^0-9a-z]+")


def fold(value: Optional[str]) -> str:
    """Case-, accent- and whitespace-insensitive form, e.g. '  Marrïed ' -> 'married'."""
    if value is None:
        return ""
    text = unicodedata.normalize("NFKD", str(value))
    text = "".join(ch for ch in text if not unicodedata.combining(ch))
    return " ".join(text.casefold().split())


def normalize(value: Optional[str]) -> str:
    """Letters and digits only, e.g. 'Full-Time' -> 'fulltime', 'Engineering.' -> 'engineering'."""
    return _NON_ALNUM.sub("", fold(value))


@dataclass(frozen=True)
class Match:
    """Result of a lookup. `code` is None when nothing matched; `candidates` lists ties / near misses."""

    code: Optional[str]
    label: Optional[str] = None
    method: Optional[str] = None
    score: float = 0.0
    candidates: Tuple[Tuple[str, str, float], ...] = field(default_factory=tuple)

    @property
    def auto_accept(self) -> bool:
        """True when the match is reliable enough to use without review."""
        return self.method in RELIABLE_METHODS

    def __bool__(self) -> bool:
        return self.code is not None


@dataclass(frozen=True)
class _Entry:
    code: str
    label: str
    folded_label: str
    folded_code: str
    norm_label: str
    norm_code: str


class KhdaMatcher:
    """Matches Digii values against the KHDA code lists.

    master_values: {list_name: [(code, label), ...]} - rows of khda_sync.master_value.
    confirmed:     {(tenant_id, kind, digii_id): khda_code} - confirmed rows of khda_sync.digii_code_map
                   (digii_id is compared case-, accent- and whitespace-insensitively).
    aliases:       {list_name: {digii_value: code}} - optional synonyms that no string rule can find.
    """

    def __init__(
        self,
        master_values: Mapping[str, Iterable[Tuple[str, Optional[str]]]],
        confirmed: Optional[Mapping[Tuple[str, str, str], str]] = None,
        aliases: Optional[Mapping[str, Mapping[str, str]]] = None,
        *,
        prefix_min_ratio: float = 0.75,
        prefix_min_length: int = 4,
        fuzzy_threshold: float = 0.88,
        fuzzy_margin: float = 0.05,
    ) -> None:
        self.prefix_min_ratio = prefix_min_ratio
        self.prefix_min_length = prefix_min_length
        self.fuzzy_threshold = fuzzy_threshold
        self.fuzzy_margin = fuzzy_margin

        self._lists: Dict[str, List[_Entry]] = {}
        self._codes: Dict[str, Dict[str, _Entry]] = {}
        for list_name, rows in master_values.items():
            entries = []
            for code, label in rows:
                if code is None or str(code).strip() == "":
                    continue
                code = str(code).strip()
                label = (label or "").strip()
                entries.append(_Entry(code, label, fold(label), fold(code), normalize(label), normalize(code)))
            self._lists[list_name] = entries
            self._codes[list_name] = {e.code: e for e in entries}

        self._confirmed: Dict[Tuple[str, str, str], str] = {}
        for (tenant_id, kind, digii_id), code in (confirmed or {}).items():
            if code is not None and str(code).strip():
                self._confirmed[(str(tenant_id), kind, fold(digii_id))] = str(code).strip()

        self._aliases: Dict[str, Dict[str, str]] = {
            list_name: {fold(value): str(code).strip() for value, code in pairs.items()}
            for list_name, pairs in (aliases or {}).items()
        }

    # ------------------------------------------------------------------ public API

    def match(
        self,
        list_name: str,
        value: Optional[str],
        *,
        tenant_id: Optional[str] = None,
        kind: Optional[str] = None,
        fuzzy: bool = True,
        fuzzy_threshold: Optional[float] = None,
        prefix_min_ratio: Optional[float] = None,
    ) -> Match:
        """Return the KHDA code for `value` in `list_name`.

        kind:  digii_code_map kind to look up confirmed mappings under; defaults to `list_name`. Use it for
               mappings keyed by something other than the value, e.g. kind="degree" with value=programme_types.id.
        fuzzy: False stops after the reliable steps (confirmed / alias / exact / normalized).
        fuzzy_threshold / prefix_min_ratio: override the matcher-wide values for this lookup.
        """
        if list_name not in self._lists:
            raise KeyError(f"unknown KHDA list {list_name!r}")
        if value is None or str(value).strip() == "":
            return Match(None)

        hit = self._confirmed_match(list_name, value, tenant_id, kind or list_name)
        if hit:
            return hit
        hit = self._alias_match(list_name, value)
        if hit:
            return hit
        if kind is not None and kind != list_name:
            return Match(None)          # value is a key (e.g. an id), not text: no string matching

        hit = self._exact_match(list_name, value) or self._normalized_match(list_name, value)
        if hit or not fuzzy:
            return hit or Match(None)
        return (self._prefix_match(list_name, value, prefix_min_ratio)
                or self._fuzzy_match(list_name, value, fuzzy_threshold))

    def code(self, list_name: str, value: Optional[str], default: Optional[str] = None, **kwargs) -> Optional[str]:
        """Code only, `default` when nothing matched - mirrors COALESCE(lookup, default) in the reports."""
        return self.match(list_name, value, **kwargs).code or default

    def lists(self) -> Sequence[str]:
        return tuple(self._lists)

    # ------------------------------------------------------------------ steps

    def _entry(self, list_name: str, code: str) -> Optional[_Entry]:
        return self._codes[list_name].get(code)

    def _confirmed_match(self, list_name, value, tenant_id, kind) -> Optional[Match]:
        if tenant_id is None:
            return None
        code = self._confirmed.get((str(tenant_id), kind, fold(value)))
        entry = self._entry(list_name, code) if code else None
        return Match(entry.code, entry.label, "confirmed", 1.0) if entry else None

    def _alias_match(self, list_name, value) -> Optional[Match]:
        code = self._aliases.get(list_name, {}).get(fold(value))
        entry = self._entry(list_name, code) if code else None
        return Match(entry.code, entry.label, "alias", 1.0) if entry else None

    def _exact_match(self, list_name, value) -> Optional[Match]:
        folded = fold(value)
        for e in self._lists[list_name]:
            if folded in (e.folded_label, e.folded_code):
                return Match(e.code, e.label, "exact", 1.0)
        return None

    def _normalized_match(self, list_name, value) -> Optional[Match]:
        norm = normalize(value)
        if not norm:
            return None
        hits = [e for e in self._lists[list_name] if norm in (e.norm_label, e.norm_code)]
        if len(hits) == 1:
            return Match(hits[0].code, hits[0].label, "normalized", 1.0)
        if len(hits) > 1:               # e.g. two labels that differ only in punctuation: ambiguous
            return Match(None, candidates=tuple((e.code, e.label, 1.0) for e in hits))
        return None

    def _prefix_match(self, list_name, value, min_ratio=None) -> Optional[Match]:
        min_ratio = self.prefix_min_ratio if min_ratio is None else min_ratio
        norm = normalize(value)
        if len(norm) < self.prefix_min_length:
            return None
        hits = []
        for e in self._lists[list_name]:
            label = e.norm_label
            if not label:
                continue
            shorter, longer = sorted((norm, label), key=len)
            if longer.startswith(shorter):
                ratio = len(shorter) / len(longer)
                if ratio >= min_ratio:
                    hits.append((e, ratio))
        if len(hits) == 1:
            e, ratio = hits[0]
            return Match(e.code, e.label, "prefix", ratio)
        if len(hits) > 1:
            return Match(None, candidates=tuple((e.code, e.label, r) for e, r in hits))
        return None

    def _fuzzy_match(self, list_name, value, threshold=None) -> Match:
        threshold = self.fuzzy_threshold if threshold is None else threshold
        norm = normalize(value)
        if len(norm) < self.prefix_min_length:
            return Match(None)
        scored = []
        for e in self._lists[list_name]:
            if not e.norm_label:
                continue
            # one string inside the other is not a typo ('unmarried' contains 'married'): the prefix step judges
            # those, fuzzy must not accept them
            if e.norm_label in norm or norm in e.norm_label:
                continue
            scored.append((SequenceMatcher(None, norm, e.norm_label).ratio(), e))
        scored.sort(key=lambda s: s[0], reverse=True)
        top = tuple((e.code, e.label, round(s, 4)) for s, e in scored[:3])
        if not scored:
            return Match(None)
        best_score, best = scored[0]
        runner_up = scored[1][0] if len(scored) > 1 else 0.0
        if best_score >= threshold and best_score - runner_up >= self.fuzzy_margin:
            return Match(best.code, best.label, "fuzzy", best_score, top)
        return Match(None, candidates=top)

# ---------------------------------------------------------------------- helpers

def _text(value) -> str:
    """The cell as trimmed text; '' for empty / NULL cells."""
    text = "" if value is None else str(value).strip()
    return "" if text.upper() == "NULL" else text


def _by_lower(header) -> dict:
    """{lower-case header: actual header}, for case-insensitive column lookups."""
    return {h.strip().lower(): h for h in header}


def _is_excel(path: Path) -> bool:
    return path.suffix.lower() in (".xlsx", ".xlsm")


# ---------------------------------------------------------------------- reading / writing

def read_table(path: Path):
    """(header, rows as dicts) from a .csv or .xlsx file (first sheet)."""
    if _is_excel(path):
        from openpyxl import load_workbook
        wb = load_workbook(path, read_only=True, data_only=True)
        try:
            rows = wb.worksheets[0].iter_rows(values_only=True)
            header = [str(h) if h is not None else "" for h in next(rows)]
            return header, [dict(zip(header, r)) for r in rows if any(v is not None for v in r)]
        finally:
            wb.close()
    with path.open(newline="", encoding="utf-8-sig") as f:
        reader = csv.DictReader(f)
        return list(reader.fieldnames or []), [dict(r) for r in reader]


def write_table(path: Path, header, rows, review):
    """Write the data and the review list; returns the review file for .csv (None for .xlsx: sheet 'Review')."""
    data = [[r.get(h) for h in header] for r in rows]
    if _is_excel(path):
        from openpyxl import Workbook
        wb = Workbook()
        for ws, head, body in ((wb.active, header, data), (wb.create_sheet("Review"), REVIEW_HEADER, review)):
            ws.append(head)
            for r in body:
                ws.append(r)
        wb.active.title = "Data"
        wb.save(path)
        return None
    review_path = path.with_name(path.stem + "_review.csv")
    for target, head, body in ((path, header, data), (review_path, REVIEW_HEADER, review)):
        with target.open("w", newline="", encoding="utf-8") as f:
            w = csv.writer(f)
            w.writerow(head)
            w.writerows(body)
    return review_path


# ---------------------------------------------------------------------- matching

def resolve(matcher: KhdaMatcher, spec: dict, value, strict: bool):
    """(KHDA code, Match) for one cell."""
    text = _text(value)
    if not text:
        return spec.get("blank", spec["default"]), Match(None, method="blank")

    m = matcher.match(spec["list"], text, tenant_id=_TENANT, fuzzy=spec.get("fuzzy", True),
                      fuzzy_threshold=spec.get("fuzzy_threshold"), prefix_min_ratio=spec.get("prefix_min_ratio"))
    alias = {fold(k): v for k, v in spec.get("aliases", {}).items()}.get(fold(text))
    if alias is not None and (not m.code or m.method in GUESS_METHODS):     # column synonyms beat guesses
        m = Match(alias, method="alias", score=1.0)

    if m.code and (m.auto_accept or not strict):
        return m.code, m
    return spec["default"], m


def apply_codes(report: str, header, rows, matcher: KhdaMatcher, strict: bool = False):
    """Replace the coded columns of `rows` with KHDA codes; returns (rows, review list)."""
    config = REPORTS[report]
    by_lower = _by_lower(header)
    columns = {}                                         # actual header -> spec
    for name, spec in config["columns"].items():
        actual = by_lower.get(name.lower())
        if actual is None:
            print(f"warning: column {name!r} not in the input, skipped", file=sys.stderr)
        elif spec["list"] not in matcher.lists():
            print(f"warning: KHDA list {spec['list']!r} not loaded, column {name!r} left as is", file=sys.stderr)
        else:
            columns[actual] = spec

    cache, review = {}, {}                               # (column, value) -> (code, Match) / review row
    for row in rows:
        for col, spec in columns.items():
            raw = row.get(col)
            key = (col, _text(raw))
            if key not in cache:
                cache[key] = resolve(matcher, spec, raw, strict)
            code, m = cache[key]
            row[col] = code

            other_col = by_lower.get(spec.get("other_column", "").lower())
            if other_col:
                if m.code and code == m.code:            # coded: nothing to put in "other"
                    row[other_col] = None
                elif not row.get(other_col):
                    row[other_col] = raw if key[1] else None

            if m.method != "blank" and not m.auto_accept:       # guessed or unmatched -> review
                if key not in review:
                    near = "; ".join(f"{c} = {l} ({s:.2f})" for c, l, s in m.candidates)
                    review[key] = [col, key[1], 0, code, m.method or "no match",
                                   round(m.score, 3) if m.code else None, near]
                review[key][2] += 1

    if "aggregate" in config:
        rows = aggregate(rows, config["aggregate"], by_lower)
    return rows, list(review.values())


def detect_report(header) -> str:
    """The report with all its coded columns in the input, else the one with the most of them."""
    present = set(_by_lower(header))
    scores = {name: sum(c.lower() in present for c in cfg["columns"]) for name, cfg in REPORTS.items()}
    full = [name for name, cfg in REPORTS.items() if scores[name] == len(cfg["columns"])]
    best = max(scores.values())
    candidates = full or [name for name, s in scores.items() if s == best and s > 0]
    if len(candidates) == 1:
        return candidates[0]
    sys.exit("could not tell which report this is" + (f" (could be: {', '.join(sorted(candidates))})" if candidates else "")
             + " - set REPORT at the top of this script")


def _number(value) -> Decimal:
    try:
        return Decimal(_text(value) or 0)
    except InvalidOperation:
        return Decimal(0)


def aggregate(rows, spec: dict, by_lower: dict):
    """Merge rows with the same key columns: sum the "sum" columns, keep the latest "max" value."""
    def cols(names):
        return [by_lower.get(n.lower(), n) for n in names]

    keys, sums, maxes = cols(spec["keys"]), cols(spec.get("sum", [])), cols(spec.get("max", []))
    groups = {}
    for row in rows:
        k = tuple(row.get(c) for c in keys)
        if k not in groups:
            groups[k] = {**row, **{s: Decimal(0) for s in sums}}
        g = groups[k]
        for s in sums:
            g[s] += _number(row.get(s))
        for m in maxes:
            if _text(row.get(m)) and (not _text(g.get(m)) or str(row.get(m)) > str(g.get(m))):
                g[m] = row.get(m)
    for g in groups.values():
        for s in sums:
            g[s] = int(g[s]) if g[s] == g[s].to_integral_value() else float(g[s])
    return list(groups.values())


# ---------------------------------------------------------------------- KHDA lists

def _read_export(path: Path, required: set, setting: str):
    if not path.is_file():
        sys.exit(f"file not found: {path}  (set {setting} at the top of this script)")
    header, rows = read_table(path)
    cols = _by_lower(header)
    if not required <= set(cols):
        sys.exit(f"{path} needs the columns {', '.join(sorted(required))} (found: {', '.join(header)})")
    return cols, rows


def load_master_values_file(path: Path) -> dict:
    """{list_name: [(code, label), ...]} from an export of: SELECT list_name, code, label FROM khda_sync.master_value"""
    cols, rows = _read_export(path, {"list_name", "code", "label"}, "MASTER_PATH")
    master_values = {}
    for r in rows:
        name, code = _text(r.get(cols["list_name"])), _text(r.get(cols["code"]))
        if name and code:
            master_values.setdefault(name, []).append((code, r.get(cols["label"])))
    if not master_values:
        sys.exit(f"{path} has no KHDA list rows")
    return master_values


def load_confirmed_file(path: Path) -> dict:
    """{(tenant, list, Digii value): code} from an export of: SELECT kind, digii_id, digii_label, khda_code
    FROM khda_sync.digii_code_map WHERE tenant_id = ... AND khda_code IS NOT NULL.
    Each row matches on its digii_id and on its digii_label."""
    cols, rows = _read_export(path, {"kind", "digii_id", "khda_code"}, "CONFIRMED_PATH")
    if "tenant_id" in cols:
        tenants = {_text(r.get(cols["tenant_id"])) for r in rows} - {""}
        if len(tenants) > 1:
            sys.exit(f"{path} has several tenants ({', '.join(sorted(tenants))}): export one tenant only")
    value_cols = [cols[c] for c in ("digii_id", "digii_label") if c in cols]
    confirmed = {}
    for r in rows:
        kind, code = _text(r.get(cols["kind"])), _text(r.get(cols["khda_code"]))
        if not kind or not code:
            continue
        list_name = KIND_TO_LIST.get(kind, kind)
        for c in value_cols:
            value = _text(r.get(c))
            if value:
                confirmed.setdefault((_TENANT, list_name, value), code)
    return confirmed


def main() -> None:
    p = argparse.ArgumentParser(description="Apply KHDA codes (fuzzy matching) to exported report data")
    p.add_argument("input", nargs="?", type=Path, default=Path(INPUT_PATH), help="query output (.csv / .xlsx)")
    p.add_argument("output", nargs="?", type=Path, default=Path(OUTPUT_PATH), help="result file (.csv / .xlsx)")
    p.add_argument("--report", default=REPORT, choices=sorted(REPORTS), help="default: detected from the columns")
    p.add_argument("--master", type=Path, default=Path(MASTER_PATH), help="khda_sync.master_value export")
    p.add_argument("--confirmed", type=Path, default=Path(CONFIRMED_PATH) if CONFIRMED_PATH else None,
                   help="confirmed khda_sync.digii_code_map export")
    p.add_argument("--strict", action="store_true", default=STRICT, help="do not apply prefix / fuzzy guesses")
    args = p.parse_args()
    if not args.input.is_file():
        sys.exit(f"input file not found: {args.input}  (set INPUT_PATH at the top of this script)")


    master_values = load_master_values_file(args.master)
    confirmed = load_confirmed_file(args.confirmed) if args.confirmed else {}
    matcher = KhdaMatcher(master_values, confirmed)
    print(f"{sum(map(len, master_values.values()))} KHDA list entries, {len(confirmed)} confirmed mappings")

    header, rows = read_table(args.input)
    report = args.report or detect_report(header)
    print(f"report: {report}" + ("" if args.report else " (detected from the columns)"))
    rows, review = apply_codes(report, header, rows, matcher, strict=args.strict)
    review_path = write_table(args.output, header, rows, review)

    guessed = sum(1 for r in review if r[4] in GUESS_METHODS)
    print(f"{len(rows)} rows written to {args.output}")
    print(f"{len(review)} values to review ({guessed} guessed, {len(review) - guessed} not matched)"
          + (f" -> {review_path}" if review_path else " -> sheet 'Review'"))


if __name__ == "__main__":
    main()

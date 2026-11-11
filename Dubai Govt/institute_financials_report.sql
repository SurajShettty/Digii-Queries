-- Institute Financials report (CHEDS/KHDA INSTITUTE - FINANCIALS sheet, Annual).
-- One row per institution (college), fiscal year and Finance Type Code, columns in the order of the spec (seq 1 - 71).
--   BD (Budget) = planned amounts, AC (Actual) = actual amounts of the budget lines.
-- Filter: {{fiscal_year}} = current fiscal year (start year of the budget financial year), e.g. 2026 (2026-27).
--   Two rows per institution: BD for {{fiscal_year}} and AC for {{fiscal_year}} - 1, as required by the spec.
-- Source: Budget Management
--   budget (financial_year '2026-27' -> Fiscal Year 2026) -> budget_center_link (expense / income centre of the budget)
--   -> budget_center_category_link (category under that centre) -> budget_planned_amount / budget_actual_amount (per period).
--   Each centre link (parent centre and sub-centre) carries its own amounts, so all lines are summed.  To Be Checked:
--   confirm parent centre plans do not already include the sub-centre plans.
--   Budgets: status ACTIVE only (DRAFT / ARCHIVED excluded); centre links with active_flag = 0 excluded.
-- Budget categories / centres are free named, so each line is classified into a CHEDS line by keywords (To Be Checked,
--   rename categories / centres or extend the patterns to match the institution's chart):
--   EXPENSE type (category): Salaries (integration source PAYROLL or salary / wage / benefit / allowance), Rent / lease,
--     Scholarships & grants, Staff development (training / conference), Intellectual property, Other costs,
--     CAPEX (category capex_enabled or integration source ASSET), else OPEX.
--   EXPENSE function (category + centre + parent centre names): Library, Research, Infrastructure, Welfare (hostel /
--     transport / food), Student, Other, else Academic when the centre or its parent is academic, else Administrative.
--   INCOME line (category + centre + parent centre names): research grants (government / industry), endowments, patents,
--     joint ventures, in-kind, welfare services, tuition (UG credit / UG non-credit / graduate), consultation,
--     federal / local government, private donations, other internal (fees / charges), else other external.
--   Research funds (seq 61 - 67): income lines mentioning research, split by funding source keywords.
-- Depreciation (CAPEX "with depreciation" columns) = straight-line yearly charge from the category's useful life and
--   residual value: (amount - residual) * LEAST(1, 12 / useful life in months). Categories without a useful life add 0.
--   To Be Checked: spec expects net book value from Asset Management.
-- Indirect research percentages have no source in Budget (Enhancement Required) and are NULL.
-- Amounts in the budget currency (expected AED), 2 decimals; 0 when nothing is booked.
-- MySQL 8 (REGEXP, no CTEs needed).
SELECT
    COALESCE(NULLIF(TRIM(crd.regulator_institution_code), ''),
             c.university_code)                                         AS `Institution Code`,              -- regulator institution code, falls back to the university code
    c.college_name                                                      AS `Institution Name`,
    f.fiscal_year                                                       AS `Fiscal Year`,
    f.finance_type                                                      AS `Finance Type Code`,             -- BD = planned, AC = actual
    -- CAPEX (seq 5 - 18)
    ROUND(f.capex_acad_dep, 2)                                          AS `Capital Expenses (Academic)`,
    ROUND(f.capex_acad, 2)                                              AS `Capital Expenses (Academic) Actual without depreciation`,
    ROUND(f.capex_admin_dep, 2)                                         AS `Capital Expenses (Administrative)`,
    ROUND(f.capex_admin, 2)                                             AS `Capital Expenses (Administrative)(Actual without depreciation)`,
    ROUND(f.capex_infra_dep, 2)                                         AS `Capital Expenses (Infrastructure)`,
    ROUND(f.capex_infra, 2)                                             AS `Capital Expenses (Infrastructure)(Actual without depreciation)`,
    ROUND(f.capex_library_dep, 2)                                       AS `Capital Expenses (Library)`,
    ROUND(f.capex_library, 2)                                           AS `Capital Expenses (Library) - Without depreciation`,
    ROUND(f.capex_research_dep, 2)                                      AS `Capital Expenses (Research)`,
    ROUND(f.capex_research, 2)                                          AS `Capital Expenses (Research)(Actual without depreciation)`,
    ROUND(f.capex_student, 2)                                           AS `Capital Expenses (Student) (Actual without depreciation)`,
    ROUND(f.capex_welfare, 2)                                           AS `Capital Expenses (Welfare Services) (Actual without depreciation)`,
    ROUND(f.capex_other, 2)                                             AS `Capital Expenses (Other Capital Expenses) (Actual without depreciation)`,
    NULL                                                                AS `% of total CAPEX which was spent indirectly on research`, -- Enhancement Required
    -- OPEX (seq 19 - 28)
    ROUND(f.opex_acad, 2)                                               AS `Operational Expenses (Academic)`,
    ROUND(f.opex_admin, 2)                                              AS `Operational Expenses (Administrative)`,
    ROUND(f.opex_infra, 2)                                              AS `Operational Expenses (Infrastructure)`,
    ROUND(f.opex_library, 2)                                            AS `Operational Expenses (Library)`,
    ROUND(f.opex_research, 2)                                           AS `Operational Expenses (Research)`,
    ROUND(f.opex_ip, 2)                                                 AS `Intellectual property rights ( Trademarks, patents, copyrights)`,
    ROUND(f.opex_student, 2)                                            AS `Operational Expenses (Student)`,
    ROUND(f.opex_welfare, 2)                                            AS `Operational Expenses (Welfare Services)`,
    ROUND(f.opex_other, 2)                                              AS `Operational Expenses (Others)`,
    NULL                                                                AS `% of total OPEX which was spent indirectly on research`, -- Enhancement Required
    -- Salaries & benefits (seq 29 - 36); To Be Checked: spec expects these from Payroll Management
    ROUND(f.sal_acad_support, 2)                                        AS `Salaries & Benefits (Academic Support)`,
    ROUND(f.sal_admin, 2)                                               AS `Salaries & Benefits (Administrative Services)`,
    ROUND(f.sal_faculty_ft, 2)                                          AS `Salaries & Benefits (Faculty/FT)`,
    ROUND(f.sal_pt_overload, 2)                                         AS `Salaries & Benefits (Faculty/PT + FT Overload)`,
    ROUND(f.sal_pt_other, 2)                                            AS `Salaries & Benefits (Faculty/PT + FT Other payments)`,
    ROUND(f.sal_research, 2)                                            AS `Salaries & Benefits (Total Yearly Salary of Full Time Research staff)`,
    ROUND(f.sal_student_services, 2)                                    AS `Salaries & Benefits (Student Services)`,
    NULL                                                                AS `% of total salaries and benefits spent indirectly on research`, -- Enhancement Required
    -- Other expenses (seq 37 - 42)
    ROUND(f.oth_rent, 2)                                                AS `Other Expenses (Rent)`,
    ROUND(f.oth_scholarship, 2)                                         AS `Other Expenses (Scholarships And Grants)`,
    ROUND(f.oth_staff_dev_acad, 2)                                      AS `Other Expenses (Staff Development - Academic Staff)`,
    ROUND(f.oth_staff_dev_nonacad, 2)                                   AS `Other Expenses (Staff Development - Non-Academic Staff)`,
    ROUND(f.oth_cost, 2)                                                AS `Other Expenses (Other Costs)`,
    NULL                                                                AS `% of Other expenses spent INDIRECTLY on research`, -- Enhancement Required
    ROUND(f.total_expenses, 2)                                          AS `Total Budget/Expenses`,         -- all expense lines, without depreciation
    -- Revenue (seq 44 - 60)
    ROUND(f.rev_ug_credit, 2)                                           AS `Revenue (Tuition Fees/Undergraduate Credited Courses)`,
    ROUND(f.rev_ug_noncredit, 2)                                        AS `Revenue (Tuition Fees/Undergraduate Non Credited Courses)`,
    ROUND(f.rev_graduate, 2)                                            AS `Revenue (Tuition Fees/Graduate Program)`,
    ROUND(f.rev_donation, 2)                                            AS `Revenue (Private Entity Donations)`,
    ROUND(f.rev_local_gov, 2)                                           AS `Revenue (Local Government)`,
    ROUND(f.rev_federal_gov, 2)                                         AS `Revenue (Federal Government)`,
    ROUND(f.rev_research_industry, 2)                                   AS `Revenue (External Research Grants- Industry )`,
    ROUND(f.rev_research_gov, 2)                                        AS `Revenue (External Research Grants)`,
    ROUND(f.rev_endowment, 2)                                           AS `Revenue (Endowments)`,
    ROUND(f.rev_patent, 2)                                              AS `Revenue (Patents)`,
    ROUND(f.rev_jv, 2)                                                  AS `Revenue (joint ventures)`,
    ROUND(f.rev_inkind, 2)                                              AS `Revenue (Inkind)`,
    ROUND(f.rev_welfare, 2)                                             AS `Revenue (Revenues Generated By Welfare Services)`,
    ROUND(f.rev_consult, 2)                                             AS `Revenue (Revenues from Cooperations) Consultation Services)`,
    ROUND(f.rev_other_internal, 2)                                      AS `Revenue (Other Internal Revenues)`,
    ROUND(f.rev_other_external, 2)                                      AS `Revenue (Other External Revenues)`,
    ROUND(f.total_revenue, 2)                                           AS `Total Revenue`,
    -- Research funds (seq 61 - 70)
    ROUND(f.rf_institution, 2)                                          AS `Research fund (Amount provided by the institution for intramural research )`,
    ROUND(f.rf_federal, 2)                                              AS `Research fund (Amount provided by a federal entity )`,
    ROUND(f.rf_local, 2)                                                AS `Research fund (Amount provided by a local governmental entity)`,
    ROUND(f.rf_private_uae, 2)                                          AS `Research fund (Amount provided by a private UAE entity )`,
    ROUND(f.rf_nonprofit, 2)                                            AS `Research fund (Amount provided by a private NON PROFIT UAE entity )`,
    ROUND(f.rf_foreign, 2)                                              AS `Research fund (Amount provided by a foreign entity )`,
    ROUND(f.rf_other, 2)                                                AS `Research Funds (received from entities not covered by above categories)`,
    ROUND(f.rf_extramural, 2)                                           AS `Research funds allocated for extramural research`, -- expense lines mentioning extramural
    ROUND(f.rf_institution + f.rf_federal + f.rf_local + f.rf_private_uae + f.rf_nonprofit
          + f.rf_foreign + f.rf_other + f.rf_extramural, 2)             AS `Total Funding received/available for Research`, -- sum of seq 61 - 68
    ROUND(f.research_expenses, 2)                                       AS `Total budget/ expenses on R&D`, -- To Be Checked: direct research lines only (research function + IP), indirect share not available
    DATE_FORMAT(f.last_updated, '%Y-%m-%d')                             AS `Last Updated`
FROM (
    -- pivot of the classified budget lines per college, fiscal year and finance type
    SELECT
        l.college_id,
        l.fiscal_year,
        l.finance_type,
        SUM(IF(l.grp = 'CAPEX' AND l.fn = 'ACADEMIC',       l.dep, 0))    AS capex_acad_dep,
        SUM(IF(l.grp = 'CAPEX' AND l.fn = 'ACADEMIC',       l.amount, 0)) AS capex_acad,
        SUM(IF(l.grp = 'CAPEX' AND l.fn = 'ADMINISTRATIVE', l.dep, 0))    AS capex_admin_dep,
        SUM(IF(l.grp = 'CAPEX' AND l.fn = 'ADMINISTRATIVE', l.amount, 0)) AS capex_admin,
        SUM(IF(l.grp = 'CAPEX' AND l.fn = 'INFRA',          l.dep, 0))    AS capex_infra_dep,
        SUM(IF(l.grp = 'CAPEX' AND l.fn = 'INFRA',          l.amount, 0)) AS capex_infra,
        SUM(IF(l.grp = 'CAPEX' AND l.fn = 'LIBRARY',        l.dep, 0))    AS capex_library_dep,
        SUM(IF(l.grp = 'CAPEX' AND l.fn = 'LIBRARY',        l.amount, 0)) AS capex_library,
        SUM(IF(l.grp = 'CAPEX' AND l.fn = 'RESEARCH',       l.dep, 0))    AS capex_research_dep,
        SUM(IF(l.grp = 'CAPEX' AND l.fn = 'RESEARCH',       l.amount, 0)) AS capex_research,
        SUM(IF(l.grp = 'CAPEX' AND l.fn = 'STUDENT',        l.amount, 0)) AS capex_student,
        SUM(IF(l.grp = 'CAPEX' AND l.fn = 'WELFARE',        l.amount, 0)) AS capex_welfare,
        SUM(IF(l.grp = 'CAPEX' AND l.fn = 'OTHER',          l.amount, 0)) AS capex_other,
        SUM(IF(l.grp = 'OPEX'  AND l.fn = 'ACADEMIC',       l.amount, 0)) AS opex_acad,
        SUM(IF(l.grp = 'OPEX'  AND l.fn = 'ADMINISTRATIVE', l.amount, 0)) AS opex_admin,
        SUM(IF(l.grp = 'OPEX'  AND l.fn = 'INFRA',          l.amount, 0)) AS opex_infra,
        SUM(IF(l.grp = 'OPEX'  AND l.fn = 'LIBRARY',        l.amount, 0)) AS opex_library,
        SUM(IF(l.grp = 'OPEX'  AND l.fn = 'RESEARCH',       l.amount, 0)) AS opex_research,
        SUM(IF(l.grp = 'IP',                                l.amount, 0)) AS opex_ip,
        SUM(IF(l.grp = 'OPEX'  AND l.fn = 'STUDENT',        l.amount, 0)) AS opex_student,
        SUM(IF(l.grp = 'OPEX'  AND l.fn = 'WELFARE',        l.amount, 0)) AS opex_welfare,
        SUM(IF(l.grp = 'OPEX'  AND l.fn = 'OTHER',          l.amount, 0)) AS opex_other,
        SUM(IF(l.grp = 'SALARY' AND l.sal = 'ACAD_SUPPORT', l.amount, 0)) AS sal_acad_support,
        SUM(IF(l.grp = 'SALARY' AND l.sal = 'ADMIN',        l.amount, 0)) AS sal_admin,
        SUM(IF(l.grp = 'SALARY' AND l.sal = 'FACULTY_FT',   l.amount, 0)) AS sal_faculty_ft,
        SUM(IF(l.grp = 'SALARY' AND l.sal = 'PT_OVERLOAD',  l.amount, 0)) AS sal_pt_overload,
        SUM(IF(l.grp = 'SALARY' AND l.sal = 'PT_OTHER',     l.amount, 0)) AS sal_pt_other,
        SUM(IF(l.grp = 'SALARY' AND l.sal = 'RESEARCH',     l.amount, 0)) AS sal_research,
        SUM(IF(l.grp = 'SALARY' AND l.sal = 'STUDENT_SERVICES', l.amount, 0)) AS sal_student_services,
        SUM(IF(l.grp = 'RENT',                              l.amount, 0)) AS oth_rent,
        SUM(IF(l.grp = 'SCHOLARSHIP',                       l.amount, 0)) AS oth_scholarship,
        SUM(IF(l.grp = 'STAFF_DEV' AND l.is_academic = 1,   l.amount, 0)) AS oth_staff_dev_acad,
        SUM(IF(l.grp = 'STAFF_DEV' AND l.is_academic = 0,   l.amount, 0)) AS oth_staff_dev_nonacad,
        SUM(IF(l.grp = 'OTHER_COST',                        l.amount, 0)) AS oth_cost,
        SUM(IF(l.line_type = 'EXPENSE',                     l.amount, 0)) AS total_expenses,
        SUM(IF(l.rev = 'UG_CREDIT',                         l.amount, 0)) AS rev_ug_credit,
        SUM(IF(l.rev = 'UG_NONCREDIT',                      l.amount, 0)) AS rev_ug_noncredit,
        SUM(IF(l.rev = 'GRADUATE',                          l.amount, 0)) AS rev_graduate,
        SUM(IF(l.rev = 'DONATION',                          l.amount, 0)) AS rev_donation,
        SUM(IF(l.rev = 'LOCAL_GOV',                         l.amount, 0)) AS rev_local_gov,
        SUM(IF(l.rev = 'FEDERAL_GOV',                       l.amount, 0)) AS rev_federal_gov,
        SUM(IF(l.rev = 'RESEARCH_INDUSTRY',                 l.amount, 0)) AS rev_research_industry,
        SUM(IF(l.rev = 'RESEARCH_GOV',                      l.amount, 0)) AS rev_research_gov,
        SUM(IF(l.rev = 'ENDOWMENT',                         l.amount, 0)) AS rev_endowment,
        SUM(IF(l.rev = 'PATENT',                            l.amount, 0)) AS rev_patent,
        SUM(IF(l.rev = 'JV',                                l.amount, 0)) AS rev_jv,
        SUM(IF(l.rev = 'INKIND',                            l.amount, 0)) AS rev_inkind,
        SUM(IF(l.rev = 'WELFARE',                           l.amount, 0)) AS rev_welfare,
        SUM(IF(l.rev = 'CONSULT',                           l.amount, 0)) AS rev_consult,
        SUM(IF(l.rev = 'OTHER_INTERNAL',                    l.amount, 0)) AS rev_other_internal,
        SUM(IF(l.rev = 'OTHER_EXTERNAL',                    l.amount, 0)) AS rev_other_external,
        SUM(IF(l.line_type = 'INCOME',                      l.amount, 0)) AS total_revenue,
        SUM(IF(l.rf = 'INSTITUTION',                        l.amount, 0)) AS rf_institution,
        SUM(IF(l.rf = 'FEDERAL',                            l.amount, 0)) AS rf_federal,
        SUM(IF(l.rf = 'LOCAL',                              l.amount, 0)) AS rf_local,
        SUM(IF(l.rf = 'PRIVATE_UAE',                        l.amount, 0)) AS rf_private_uae,
        SUM(IF(l.rf = 'NONPROFIT',                          l.amount, 0)) AS rf_nonprofit,
        SUM(IF(l.rf = 'FOREIGN',                            l.amount, 0)) AS rf_foreign,
        SUM(IF(l.rf = 'OTHER',                              l.amount, 0)) AS rf_other,
        SUM(IF(l.line_type = 'EXPENSE' AND l.txt REGEXP 'extramural', l.amount, 0)) AS rf_extramural,
        SUM(IF(l.line_type = 'EXPENSE' AND (l.fn = 'RESEARCH' OR l.grp = 'IP'), l.amount, 0)) AS research_expenses,
        MAX(l.last_updated)                                               AS last_updated
    FROM (
        -- classified budget lines
        SELECT
            x.*,
            -- expense group
            CASE WHEN x.line_type <> 'EXPENSE' THEN NULL
                 WHEN x.integration_source = 'PAYROLL'
                      OR x.cat_txt REGEXP 'salar|payroll|wage|remunerat|compensation|benefit|allowance'       THEN 'SALARY'
                 WHEN x.cat_txt REGEXP '(^|[^a-z])rent|lease'                                                THEN 'RENT'
                 WHEN x.cat_txt REGEXP 'scholarship|stipend|bursar|financial aid|grant'                      THEN 'SCHOLARSHIP'
                 WHEN x.cat_txt REGEXP 'staff dev|professional dev|faculty dev|training|workshop|conference'  THEN 'STAFF_DEV'
                 WHEN x.cat_txt REGEXP 'patent|trademark|copyright|intellectual'                             THEN 'IP'
                 WHEN x.capex_enabled = 1 OR x.integration_source = 'ASSET'                                  THEN 'CAPEX'
                 WHEN x.cat_txt REGEXP 'other cost|other expense|miscellaneous'                              THEN 'OTHER_COST'
                 ELSE 'OPEX' END                                                                             AS grp,
            -- expense function
            CASE WHEN x.line_type <> 'EXPENSE' THEN NULL
                 WHEN x.txt REGEXP 'librar'                                                                  THEN 'LIBRARY'
                 WHEN x.txt REGEXP 'research'                                                                THEN 'RESEARCH'
                 WHEN x.txt REGEXP 'infra|facilit|estate|building|construction|renovat|maintenance'          THEN 'INFRA'
                 WHEN x.txt REGEXP 'welfare|hostel|accommodation|housing|dorm|transport|canteen|cafeter|food|meal' THEN 'WELFARE'
                 WHEN x.txt REGEXP 'student|counsel|career|sport|club|activit'                               THEN 'STUDENT'
                 WHEN x.txt REGEXP '(^|[^a-z])other|miscellaneous'                                           THEN 'OTHER'
                 WHEN x.is_academic = 1                                                                      THEN 'ACADEMIC'
                 ELSE 'ADMINISTRATIVE' END                                                                   AS fn,
            -- salary line
            CASE WHEN x.line_type <> 'EXPENSE' THEN NULL
                 WHEN x.txt REGEXP 'research'                                                                THEN 'RESEARCH'
                 WHEN x.txt REGEXP 'student|counsel|advis|medical|welfare|hostel|transport'                  THEN 'STUDENT_SERVICES'
                 WHEN x.txt REGEXP 'adjunct|part[- ]?time|overload|visiting'                                 THEN 'PT_OVERLOAD'
                 WHEN x.txt REGEXP 'bonus|consult|other pay'                                                 THEN 'PT_OTHER'
                 WHEN x.txt REGEXP 'librar|support|assistant|technician|lab|admission|registr|internship'
                      AND (x.is_academic = 1 OR x.txt REGEXP 'librar')                                       THEN 'ACAD_SUPPORT'
                 WHEN x.is_academic = 1                                                                      THEN 'FACULTY_FT'
                 ELSE 'ADMIN' END                                                                            AS sal,
            -- revenue line
            CASE WHEN x.line_type <> 'INCOME' THEN NULL
                 WHEN x.txt REGEXP 'research'
                      AND x.txt REGEXP 'gov|federal|local|public|ministry|dubai|municipal'                    THEN 'RESEARCH_GOV'
                 WHEN x.txt REGEXP 'research'                                                                THEN 'RESEARCH_INDUSTRY'
                 WHEN x.txt REGEXP 'endow'                                                                   THEN 'ENDOWMENT'
                 WHEN x.txt REGEXP 'patent|royalt|intellectual|trademark|copyright|licens'                   THEN 'PATENT'
                 WHEN x.txt REGEXP 'joint venture'                                                           THEN 'JV'
                 WHEN x.txt REGEXP 'in[- ]?kind'                                                             THEN 'INKIND'
                 WHEN x.txt REGEXP 'welfare|hostel|accommodation|housing|dorm|transport|(^|[^a-z])bus([^a-z]|$)|canteen|cafeter|food|meal' THEN 'WELFARE'
                 WHEN x.txt REGEXP 'tuition|tution|student fee|course fee|programme fee|program fee|semester fee'
                      OR x.cat_txt IN ('fee', 'fees') THEN
                     CASE WHEN x.txt REGEXP 'non[- ]?credit|remedial|foundation|toefl|ielts|prep|bridg'       THEN 'UG_NONCREDIT'
                          WHEN x.txt REGEXP 'postgrad|post[- ]grad|master|mba|ph\\.?d|doctor|(^|[^r])graduate' THEN 'GRADUATE'
                          ELSE 'UG_CREDIT' END
                 WHEN x.txt REGEXP 'consult|cooperation|corporate|training|professional service'            THEN 'CONSULT'
                 WHEN x.txt REGEXP 'federal|ministry'                                                        THEN 'FEDERAL_GOV'
                 WHEN x.txt REGEXP 'gov|dubai|municipal|public'                                              THEN 'LOCAL_GOV'
                 WHEN x.txt REGEXP 'donation|gift|philanthrop|sponsor|grant'                                 THEN 'DONATION'
                 WHEN x.txt REGEXP 'fee|charge|fine|exam|lab|registration|internal'                          THEN 'OTHER_INTERNAL'
                 ELSE 'OTHER_EXTERNAL' END                                                                   AS rev,
            -- research fund source
            CASE WHEN x.line_type <> 'INCOME' OR x.txt NOT REGEXP 'research' THEN NULL
                 WHEN x.txt REGEXP 'intramural|institution|internal|own fund'                                THEN 'INSTITUTION'
                 WHEN x.txt REGEXP 'non[- ]?profit|foundation|charit|ngo'                                    THEN 'NONPROFIT'
                 WHEN x.txt REGEXP 'foreign|international|overseas|abroad'                                   THEN 'FOREIGN'
                 WHEN x.txt REGEXP 'federal|ministry'                                                        THEN 'FEDERAL'
                 WHEN x.txt REGEXP 'local|dubai|municipal|emirate|gov|public'                                THEN 'LOCAL'
                 WHEN x.txt REGEXP 'private|industry|corporate|company'                                      THEN 'PRIVATE_UAE'
                 ELSE 'OTHER' END                                                                            AS rf,
            -- straight-line yearly depreciation of capex lines (0 when the category has no useful life)
            CASE WHEN x.capex_enabled = 1 AND x.life_months > 0
                 THEN GREATEST(x.amount - COALESCE(x.residual_value, 0), 0) * LEAST(1, 12 / x.life_months)
                 ELSE 0 END                                                                                  AS dep
        FROM (
            SELECT
                b.college_id,
                CAST(LEFT(b.financial_year, 4) AS UNSIGNED)                 AS fiscal_year,
                ft.finance_type,
                bcl.type                                                    AS line_type,
                cat.integration_source,
                COALESCE(cat.capex_enabled, 0)                              AS capex_enabled,
                cat.residual_value,
                CASE cat.useful_life_unit WHEN 'YEARS'  THEN cat.useful_life * 12
                                          WHEN 'MONTHS' THEN cat.useful_life END AS life_months,
                LOWER(TRIM(cat.name))                                       AS cat_txt,
                LOWER(CONCAT_WS(' | ', cat.name, cen.name, par.name))       AS txt,
                IF(COALESCE(cen.is_academic, 0) = 1
                   OR COALESCE(par.is_academic, 0) = 1, 1, 0)               AS is_academic,
                COALESCE(IF(ft.finance_type = 'BD', pa.amount, aa.amount), 0) AS amount,
                GREATEST(b.updated_timestamp,
                         COALESCE(IF(ft.finance_type = 'BD', pa.updated, aa.updated), b.updated_timestamp)) AS last_updated
            FROM budget b
            JOIN budget_center_link bcl           ON bcl.budget_id = b.id AND COALESCE(bcl.active_flag, 1) = 1
            JOIN budget_center cen                ON cen.id = bcl.center_id
            LEFT JOIN budget_center par           ON par.id = cen.parent_id
            JOIN budget_center_category_link ccl  ON ccl.center_link_id = bcl.id
            JOIN budget_category cat              ON cat.id = ccl.category_id
            CROSS JOIN (SELECT 'BD' AS finance_type UNION ALL SELECT 'AC') ft
            LEFT JOIN (
                SELECT category_link_id, SUM(planned_amount) AS amount,
                       MAX(COALESCE(updated_timestamp, created_timestamp)) AS updated
                FROM budget_planned_amount
                GROUP BY category_link_id
            ) pa ON pa.category_link_id = ccl.id
            LEFT JOIN (
                SELECT category_link_id, SUM(actual_amount) AS amount,
                       MAX(COALESCE(updated_timestamp, created_timestamp)) AS updated
                FROM budget_actual_amount
                GROUP BY category_link_id
            ) aa ON aa.category_link_id = ccl.id
            WHERE b.status = 'ACTIVE'
              AND CAST(LEFT(b.financial_year, 4) AS UNSIGNED)
                  = IF(ft.finance_type = 'BD', {{fiscal_year}}, {{fiscal_year}} - 1) -- BD of the fiscal year, AC of the previous one
        ) x
    ) l
    GROUP BY l.college_id, l.fiscal_year, l.finance_type
) f
JOIN college c                              ON c.college_id = f.college_id
LEFT JOIN college_regulatory_details crd    ON crd.college_id = f.college_id
ORDER BY `Institution Code`, f.fiscal_year DESC, f.finance_type DESC;

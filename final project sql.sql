create database final_project; 


select * from master_fintech_table ; 


use final_project;
go
select DB_NAME();
select count(*) from Fact_Transactions;

--TABELS !!!!!!
--costumers table 
SELECT DISTINCT
    customer_id, gender, age, governorate, signup_date,
    kyc_level, credit_score, monthly_income_egp, employment_status
INTO Dim_Customers
FROM master_fintech_table;

ALTER TABLE Dim_Customers ALTER COLUMN customer_id INT NOT NULL;
ALTER TABLE Dim_Customers ADD CONSTRAINT PK_Dim_Customers PRIMARY KEY (customer_id);
select * from Dim_Customers; 

--risk table 
SELECT DISTINCT
    customer_id, assessment_date, num_accounts, total_balance_egp,
    num_frozen_accounts, num_loans, total_loan_principal_egp,
    total_monthly_payments_egp, num_late_loans, num_defaulted_loans,
    max_days_past_due, risk_score, risk_level, loan_risk_grade, Debt_to_Income
INTO Dim_Customer_Risk
FROM master_fintech_table;

ALTER TABLE Dim_Customer_Risk ALTER COLUMN customer_id INT NOT NULL;
ALTER TABLE Dim_Customer_Risk ADD CONSTRAINT PK_Dim_Customer_Risk PRIMARY KEY (customer_id);
select * from Dim_Customer_Risk;

--merchants table 
SELECT DISTINCT
    merchant_id, category, governorate_merch,
    risk_score_merch, onboarding_date, is_online
INTO Dim_Merchants
FROM master_fintech_table;

ALTER TABLE Dim_Merchants ALTER COLUMN merchant_id INT NOT NULL;
ALTER TABLE Dim_Merchants ADD CONSTRAINT PK_Dim_Merchants PRIMARY KEY (merchant_id);
select * from Dim_Merchants; 

--transaction 
SELECT
    transaction_id, account_id, customer_id, merchant_id,
    transaction_Date, [Time], amount_egp, transaction_type,
    channel, [status], is_fraud, device_type
INTO Fact_Transactions
FROM master_fintech_table;

ALTER TABLE Fact_Transactions ALTER COLUMN transaction_id INT NOT NULL;
ALTER TABLE Fact_Transactions ADD CONSTRAINT PK_Fact_Transactions PRIMARY KEY (transaction_id);
select * from Fact_Transactions;




-- foregin keys for relations 
ALTER TABLE Fact_Transactions
    ADD CONSTRAINT fk_fact_customer FOREIGN KEY (customer_id) REFERENCES Dim_Customers(customer_id);
    ALTER TABLE Fact_Transactions
    ADD CONSTRAINT  fk_fact_merchant FOREIGN KEY (merchant_id) REFERENCES Dim_Merchants(merchant_id);
ALTER TABLE Dim_Customer_Risk
    ADD CONSTRAINT fk_risk_customer FOREIGN KEY (customer_id) REFERENCES Dim_Customers(customer_id);


    --CHECKING AND CLEANING !!!!!!



    --لو تاريخ التحويل قبل التسجيل 
SELECT COUNT(*) AS invalid_date_txns
FROM Fact_Transactions f
JOIN Dim_Customers c ON f.customer_id = c.customer_id
JOIN Dim_Merchants m ON f.merchant_id = m.merchant_id
WHERE f.transaction_Date < c.signup_date
   OR f.transaction_Date < m.onboarding_date;


   CREATE OR ALTER VIEW vw_Transactions_Audited AS
SELECT 
    f.*,
    CASE 
        WHEN f.transaction_Date < c.signup_date AND f.transaction_Date < m.onboarding_date THEN 'Before Both'
        WHEN f.transaction_Date < c.signup_date THEN 'Before Signup'
        WHEN f.transaction_Date < m.onboarding_date THEN 'Before Onboarding'
        ELSE 'Valid'
    END AS date_quality_status
FROM Fact_Transactions f
JOIN Dim_Customers c ON f.customer_id = c.customer_id
JOIN Dim_Merchants m ON f.merchant_id = m.merchant_id;
GO


SELECT date_quality_status, COUNT(*) AS txn_count
FROM vw_Transactions_Audited
GROUP BY date_quality_status;



--مقيش اخطاء في حسابات الترانزاكشان 

WITH actual_stats AS (
    SELECT customer_id,
           COUNT(*) AS actual_txn_count,
           ROUND(SUM(CAST(amount_egp AS FLOAT)), 2) AS actual_total_amount
    FROM Fact_Transactions
    GROUP BY customer_id
)
SELECT s.customer_id, s.num_transactions, a.actual_txn_count,
       s.total_txn_amount_egp, a.actual_total_amount
FROM (SELECT DISTINCT customer_id, num_transactions, total_txn_amount_egp FROM master_fintech_table) s
JOIN actual_stats a ON s.customer_id = a.customer_id
WHERE s.num_transactions <> a.actual_txn_count
   OR ABS(s.total_txn_amount_egp - a.actual_total_amount) > 1;
 
 --مفيش قيم سالب 

 SELECT
    SUM(CASE WHEN amount_egp <= 0 THEN 1 ELSE 0 END) AS non_positive_amounts
FROM Fact_Transactions;



--ANALYTICS !!!!!!


-- عدد عمليات النصب و فلوسهم 

SELECT
    [status],
    COUNT(*) AS fraud_count,
    CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER() AS DECIMAL(5,2)) AS pct_of_frauds,
    ROUND(SUM(CAST(amount_egp AS FLOAT)), 2) AS fraud_amount_egp
FROM Fact_Transactions
WHERE is_fraud = 1
GROUP BY [status]
ORDER BY fraud_count DESC;



-- عمليات الاحتيال علي مستوي المحافظات ما بين التجار و العمله 
SELECT
    CASE WHEN c.governorate = m.governorate_merch THEN 'Same Governorate'
         ELSE 'Different Governorate' END AS geo_match,
    COUNT(*) AS total_txns,
    SUM(CAST(f.is_fraud AS INT)) AS fraud_txns,
    CAST(100.0 * SUM(CAST(f.is_fraud AS INT)) / COUNT(*) AS DECIMAL(5,2)) AS fraud_rate_pct
FROM Fact_Transactions f
JOIN Dim_Customers c ON f.customer_id = c.customer_id
JOIN Dim_Merchants m ON f.merchant_id = m.merchant_id
WHERE m.is_online = 0
GROUP BY CASE WHEN c.governorate = m.governorate_merch THEN 'Same Governorate'
              ELSE 'Different Governorate' END;


--تحليل شامل للقروض و التعثر علي حسب فئه العميل 

 WITH credit_bands AS (
    SELECT
        CASE
            WHEN c.credit_score < 500 THEN 'Poor (<500)'
            WHEN c.credit_score BETWEEN 500 AND 649 THEN 'Fair (500-649)'
            WHEN c.credit_score BETWEEN 650 AND 749 THEN 'Good (650-749)'
            ELSE 'Excellent (750+)'
        END AS credit_band,
        r.Debt_to_Income,
        r.total_loan_principal_egp,
        r.num_defaulted_loans,
        r.max_days_past_due
    FROM Dim_Customers c
    JOIN Dim_Customer_Risk r ON c.customer_id = r.customer_id
    WHERE r.num_loans > 0
)
SELECT
    credit_band,
    COUNT(*) AS total_customers,
    CAST(AVG(Debt_to_Income) AS DECIMAL(6,4)) AS avg_dti,
    SUM(CAST(total_loan_principal_egp AS BIGINT)) AS total_loan_exposure,
    CAST(100.0 * SUM(CASE WHEN num_defaulted_loans > 0 THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5,2)) AS default_customer_pct,
    CAST(AVG(CAST(max_days_past_due AS FLOAT)) AS DECIMAL(6,1)) AS avg_max_dpd
FROM credit_bands
GROUP BY credit_band
ORDER BY default_customer_pct DESC;




--تحليل مجموع القروض علي حسب مستوي الريسك و نسبه التعثر في كل فئه 
SELECt
    FORMAT(SUM(CAST(total_loan_principal_egp AS BIGINT)), 'N0') AS formatted_egp,
    CONCAT(
        CAST(SUM(CAST(total_loan_principal_egp AS BIGINT)) / 1000000000.0 AS DECIMAL(10,2)),
        ' B EGP'
    ) AS display_billions
FROM Dim_Customer_Risk;

WITH grade_summary AS (
    SELECT
        r.loan_risk_grade,
        COUNT(*) AS loaners_count,
        SUM(CAST(r.total_loan_principal_egp AS BIGINT)) AS total_principal_egp,
        SUM(CAST(r.total_monthly_payments_egp AS DECIMAL(18,2))) AS total_monthly_installments,
        SUM(CASE WHEN r.num_defaulted_loans > 0 THEN 1 ELSE 0 END) AS defaulted_loaners ,
        SUM(CASE WHEN r.num_defaulted_loans > 0 THEN CAST(r.total_loan_principal_egp AS BIGINT) ELSE 0 END) AS exposure_at_default_egp,
        AVG(CAST(r.max_days_past_due AS FLOAT)) AS avg_dpd
    FROM Dim_Customer_Risk r
    WHERE r.num_loans > 0
    GROUP BY r.loan_risk_grade
)
SELECT
    loan_risk_grade,
    loaners_count,
    total_principal_egp,
    CAST(100.0 * total_principal_egp / SUM(total_principal_egp) OVER() AS DECIMAL(5,2)) AS portfolio_share_pct,
    defaulted_loaners,
    CAST(100.0 * defaulted_loaners / NULLIF(loaners_count, 0) AS DECIMAL(5,2)) AS default_rate_pct,
    exposure_at_default_egp,
    CAST(100.0 * exposure_at_default_egp / NULLIF(total_principal_egp, 0) AS DECIMAL(5,2)) AS ead_pct_of_grade,
    CAST(avg_dpd AS DECIMAL(6,1)) AS avg_max_dpd
FROM grade_summary
ORDER BY default_rate_pct DESC;


--تقسيم التعثر بالنسبه للعبئه المالي(القرض بالنسبه للدخل) و حساب التعثر و التاخير 



WITH dti_quartiles AS (
    SELECT
        customer_id,
        total_loan_principal_egp,
        Debt_to_Income,
        max_days_past_due,
        num_defaulted_loans,
        NTILE(4) OVER (ORDER BY Debt_to_Income) AS dti_tier,
        CASE
            WHEN max_days_past_due = 0 THEN '0. Current (0 Days)'
            WHEN max_days_past_due BETWEEN 1 AND 30 THEN '1. Early Late (1-30 DPD)'
            WHEN max_days_past_due BETWEEN 31 AND 90 THEN '2. Substandard (31-90 DPD)'
            ELSE '3. NPL / Default (90+ DPD)'
        END AS dpd_bucket
    FROM Dim_Customer_Risk
    WHERE num_loans > 0
)
SELECT
    dti_tier,
    CAST(MIN(Debt_to_Income) AS DECIMAL(6,4)) AS min_dti,
    CAST(MAX(Debt_to_Income) AS DECIMAL(6,4)) AS max_dti,
    COUNT(*) AS loaners,
    SUM(CASE WHEN dpd_bucket = '0. Current (0 Days)' THEN 1 ELSE 0 END) AS current_pay,
    SUM(CASE WHEN dpd_bucket = '1. Early Late (1-30 DPD)' THEN 1 ELSE 0 END) AS par_1_30_pay,
    SUM(CASE WHEN dpd_bucket = '2. Substandard (31-90 DPD)' THEN 1 ELSE 0 END) AS par_31_90_pay,
    SUM(CASE WHEN dpd_bucket = '3. NPL / Default (90+ DPD)' THEN 1 ELSE 0 END) AS npl_90_plus_pay,
    CAST(100.0 * SUM(CASE WHEN num_defaulted_loans > 0 THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5,2)) AS default_rate_pct
FROM dti_quartiles
GROUP BY dti_tier
ORDER BY dti_tier;




--ترتيب المحافظات و الحاله الوظيه من نحيه الريسك 

WITH emp_gov_risk AS (
    SELECT
        c.employment_status,
        c.governorate,
        COUNT(*) AS loaners,
        SUM(CAST(r.total_loan_principal_egp AS BIGINT)) AS total_exposure_egp,
        CAST(100.0 * SUM(CASE WHEN r.num_defaulted_loans > 0 THEN 1 ELSE 0 END) / COUNT(*) AS DECIMAL(5,2)) AS default_rate_pct
    FROM Dim_Customers c
    JOIN Dim_Customer_Risk r ON c.customer_id = r.customer_id
    WHERE r.num_loans > 0
    GROUP BY c.employment_status, c.governorate
    HAVING COUNT(*) >= 50
),
ranked_risk AS (
    SELECT
        *,
        DENSE_RANK() OVER (PARTITION BY employment_status ORDER BY default_rate_pct DESC) AS risk_rank
    FROM emp_gov_risk
)
SELECT *
FROM ranked_risk
WHERE risk_rank <= 3
ORDER BY employment_status, risk_rank;




--تقسيم القروض لشهور ونسبه كل مده و اكتر قرض استخدام 

    

WITH single_loans AS (
    SELECT
        customer_id,
        CAST(total_loan_principal_egp AS FLOAT) AS principal_egp,
        CAST(total_monthly_payments_egp AS FLOAT) AS monthly_payment_egp,
      CASE
    WHEN (CAST(total_loan_principal_egp AS FLOAT) / NULLIF(total_monthly_payments_egp, 0)) < 7.0  THEN 6
    WHEN (CAST(total_loan_principal_egp AS FLOAT) / NULLIF(total_monthly_payments_egp, 0)) < 12.5 THEN 12
    WHEN (CAST(total_loan_principal_egp AS FLOAT) / NULLIF(total_monthly_payments_egp, 0)) < 18.6 THEN 24
    WHEN (CAST(total_loan_principal_egp AS FLOAT) / NULLIF(total_monthly_payments_egp, 0)) < 23.3 THEN 36
    ELSE 60
END AS est_term_months
    FROM dbo.Dim_Customer_Risk
    WHERE num_loans = 1
),
interest_calc AS (
    SELECT
        est_term_months,
        principal_egp,
        (monthly_payment_egp * est_term_months) - principal_egp AS total_interest_egp,
        (((monthly_payment_egp * est_term_months) - principal_egp) / NULLIF(principal_egp, 0))
            / (est_term_months / 12.0) * 100.0 AS flat_annual_rate_pct
    FROM single_loans
)
SELECT
    est_term_months,
    COUNT(*) AS loans_count,
    CAST(SUM(principal_egp) / 1000000.0 AS DECIMAL(10,2)) AS total_principal_M,
    CAST(SUM(total_interest_egp) / 1000000.0 AS DECIMAL(10,2)) AS total_interest_M,
    CAST(AVG(flat_annual_rate_pct) AS DECIMAL(5,2)) AS annual_interest_pct
FROM interest_calc
GROUP BY est_term_months
ORDER BY est_term_months;




--جدول حساب الناس المشرحه للقروض المده المناسبه ليهم و العرض الي غلي الفايضه

WITH single_loans AS (
    --  تحديد المدة الفعلية لكل قرض وحساب الفايدة السنوية الثابتة 
    SELECT
        CAST(total_loan_principal_egp AS FLOAT) AS principal_egp,
        CAST(total_monthly_payments_egp AS FLOAT) AS monthly_payment_egp,
        CASE
            WHEN (CAST(total_loan_principal_egp AS FLOAT) / NULLIF(total_monthly_payments_egp, 0)) < 7.0  THEN 6
            WHEN (CAST(total_loan_principal_egp AS FLOAT) / NULLIF(total_monthly_payments_egp, 0)) < 12.5 THEN 12
            WHEN (CAST(total_loan_principal_egp AS FLOAT) / NULLIF(total_monthly_payments_egp, 0)) < 18.6 THEN 24
            WHEN (CAST(total_loan_principal_egp AS FLOAT) / NULLIF(total_monthly_payments_egp, 0)) < 23.3 THEN 36
            ELSE 60
        END AS est_term_months
    FROM dbo.Dim_Customer_Risk
    WHERE num_loans = 1
),
term_rates AS (
    -- 2. متوسط الفايدة السنوية  لكل مدة من الداتا 
    SELECT
        est_term_months,
        AVG(
            (((monthly_payment_egp * est_term_months) - principal_egp) / NULLIF(principal_egp, 0))
            / (est_term_months / 12.0) * 100.0
        ) AS standard_annual_rate_pct
    FROM single_loans
    GROUP BY est_term_months
),
clean_activity AS (
    -- 3. فحص نظافة معاملات العميل من الاحتيال
    SELECT
        customer_id,
        COUNT(*) AS total_txns,
        SUM(CAST(is_fraud AS INT)) AS fraud_txns
    FROM dbo.Fact_Transactions
    GROUP BY customer_id
),
top_100_leads AS (
    -- 4. ترتيب أول 100 عميل + تحديد القرض (75% من الدخل السنوي) + المدة الأنسب
    SELECT TOP 100
        c.customer_id,
        c.governorate,
        c.employment_status,
        c.credit_score,
        c.monthly_income_egp,
        CAST(c.monthly_income_egp * 12 * 0.75 AS DECIMAL(18,2)) AS suggested_loan_egp,
        CASE
            WHEN c.monthly_income_egp < 12000 THEN 60
            ELSE 36
        END AS recommended_term_months,
        ROW_NUMBER() OVER (ORDER BY c.credit_score DESC, c.monthly_income_egp DESC) AS priority_rank
    FROM dbo.Dim_Customers c
    JOIN dbo.Dim_Customer_Risk r ON c.customer_id = r.customer_id
    JOIN clean_activity a ON c.customer_id = a.customer_id
    WHERE r.num_loans = 0
      AND c.kyc_level = 'Full'
      AND c.credit_score >= 700
      AND c.employment_status IN ('Employed', 'Self-employed')
      AND r.num_frozen_accounts = 0
      AND a.fraud_txns = 0
    ORDER BY priority_rank
),
offers_calc AS (
    -- 5. ربط كل عميل بفايدة المدة المقترحة ليه + تحديد شريحة الخصم
    SELECT
        l.*,
        tr.standard_annual_rate_pct,
        CASE
            WHEN l.priority_rank <= 20 THEN 'Platinum VIP'
            WHEN l.priority_rank <= 50 THEN 'Gold'
            ELSE 'Silver'
        END AS offer_tier,
        CASE
            WHEN l.priority_rank <= 20 THEN 4.00
            WHEN l.priority_rank <= 50 THEN 3.00
            ELSE 2.00
        END AS discount_pct,
        (l.recommended_term_months / 12.0) AS term_years
    FROM top_100_leads l
    JOIN term_rates tr ON l.recommended_term_months = tr.est_term_months
)
SELECT
    priority_rank,
    customer_id,
    governorate,
    credit_score,
    monthly_income_egp,
    suggested_loan_egp,
    recommended_term_months,
    offer_tier,
    CAST(standard_annual_rate_pct AS DECIMAL(5,2)) AS standard_rate_pct,
    CAST(discount_pct AS DECIMAL(5,2)) AS discount_pct,
    CAST(standard_annual_rate_pct - discount_pct AS DECIMAL(5,2)) AS offer_rate_pct,

    -- القسط الشهري قبل الخصم وبعد الخصم (على كامل المدة المقترحة)
    CAST(
        (suggested_loan_egp * (1 + (standard_annual_rate_pct / 100.0) * term_years))
        / recommended_term_months
    AS DECIMAL(12,2)) AS standard_monthly_pmt,

    CAST(
        (suggested_loan_egp * (1 + ((standard_annual_rate_pct - discount_pct) / 100.0) * term_years))
        / recommended_term_months
    AS DECIMAL(12,2)) AS offer_monthly_pmt,

    -- نسبة القسط الشهري من مرتب العميل (DBR %) بعد الخصم
    CAST(
        100.0 * (
            (suggested_loan_egp * (1 + ((standard_annual_rate_pct - discount_pct) / 100.0) * term_years))
            / recommended_term_months
        ) / NULLIF(monthly_income_egp, 0)
    AS DECIMAL(5,2)) AS dbr_pct,

    -- إجمالي التوفير للعميل طول مدة القرض
    CAST(suggested_loan_egp * (discount_pct / 100.0) * term_years AS DECIMAL(12,2)) AS total_customer_savings_egp,

    -- صافي إيراد الفايدة اللي هيدخل للشركة من القرض بعد الخصم
    CAST(suggested_loan_egp * ((standard_annual_rate_pct - discount_pct) / 100.0) * term_years AS DECIMAL(12,2)) AS net_interest_revenue_egp
FROM offers_calc
ORDER BY priority_rank;


WITH single_loans AS (
    SELECT
        CAST(total_loan_principal_egp AS FLOAT) AS principal_egp,
        CAST(total_monthly_payments_egp AS FLOAT) AS monthly_payment_egp,
        CASE
            WHEN (CAST(total_loan_principal_egp AS FLOAT) / NULLIF(total_monthly_payments_egp, 0)) < 7.0  THEN 6
            WHEN (CAST(total_loan_principal_egp AS FLOAT) / NULLIF(total_monthly_payments_egp, 0)) < 12.5 THEN 12
            WHEN (CAST(total_loan_principal_egp AS FLOAT) / NULLIF(total_monthly_payments_egp, 0)) < 18.6 THEN 24
            WHEN (CAST(total_loan_principal_egp AS FLOAT) / NULLIF(total_monthly_payments_egp, 0)) < 23.3 THEN 36
            ELSE 60
        END AS est_term_months
    FROM dbo.Dim_Customer_Risk
    WHERE num_loans = 1
),
term_rates AS (
    SELECT
        est_term_months,
        AVG(
            (((monthly_payment_egp * est_term_months) - principal_egp) / NULLIF(principal_egp, 0))
            / (est_term_months / 12.0) * 100.0
        ) AS standard_annual_rate_pct
    FROM single_loans
    GROUP BY est_term_months
),
clean_activity AS (
    SELECT
        customer_id,
        SUM(CAST(is_fraud AS INT)) AS fraud_txns
    FROM dbo.Fact_Transactions
    GROUP BY customer_id
),
top_100_leads AS (
    SELECT TOP 100
        c.customer_id,
        c.credit_score,
        c.monthly_income_egp,
        CAST(c.monthly_income_egp * 12 * 0.75 AS DECIMAL(18,2)) AS suggested_loan_egp,
        CASE WHEN c.monthly_income_egp < 12000 THEN 60 ELSE 36 END AS recommended_term_months,
        ROW_NUMBER() OVER (ORDER BY c.credit_score DESC, c.monthly_income_egp DESC) AS priority_rank
    FROM dbo.Dim_Customers c
    JOIN dbo.Dim_Customer_Risk r ON c.customer_id = r.customer_id
    JOIN clean_activity a ON c.customer_id = a.customer_id
    WHERE r.num_loans = 0
      AND c.kyc_level = 'Full'
      AND c.credit_score >= 700
      AND c.employment_status IN ('Employed', 'Self-employed')
      AND r.num_frozen_accounts = 0
      AND a.fraud_txns = 0
    ORDER BY priority_rank
),
offers_detail AS (
    SELECT
        l.customer_id,
        l.credit_score,
        l.monthly_income_egp,
        l.suggested_loan_egp,
        l.recommended_term_months,
        tr.standard_annual_rate_pct,
        CASE
            WHEN l.priority_rank <= 20 THEN 4.00
            WHEN l.priority_rank <= 50 THEN 3.00
            ELSE 2.00
        END AS discount_pct,
        (l.recommended_term_months / 12.0) AS term_years
    FROM top_100_leads l
    JOIN term_rates tr ON l.recommended_term_months = tr.est_term_months
),
offers_metrics AS (
    SELECT
        credit_score,
        suggested_loan_egp,
        suggested_loan_egp * (discount_pct / 100.0) * term_years AS customer_savings_egp,
        suggested_loan_egp * ((standard_annual_rate_pct - discount_pct) / 100.0) * term_years AS net_interest_revenue_egp,
        100.0 * (
            (suggested_loan_egp * (1 + ((standard_annual_rate_pct - discount_pct) / 100.0) * term_years))
            / recommended_term_months
        ) / NULLIF(monthly_income_egp, 0) AS dbr_pct
    FROM offers_detail
)
SELECT
    COUNT(*) AS target_customers,
    MIN(credit_score) AS min_credit_score,
    MAX(credit_score) AS max_credit_score,
    CAST(SUM(suggested_loan_egp) / 1000000.0 AS DECIMAL(10,2)) AS total_loan_volume_M,
    CAST(SUM(net_interest_revenue_egp) / 1000000.0 AS DECIMAL(10,2)) AS net_interest_revenue_M,
    CAST(SUM(customer_savings_egp) / 1000000.0 AS DECIMAL(10,2)) AS total_discount_cost_M,
    CAST(AVG(dbr_pct) AS DECIMAL(5,1)) AS avg_dbr_pct,
    -- كل 1 جنيه خصم بيجيب كام جنيه فوايد للشركة (Return on Discount)
    CAST(SUM(net_interest_revenue_egp) / NULLIF(SUM(customer_savings_egp), 0) AS DECIMAL(5,2)) AS revenue_per_1_egp_discount
FROM offers_metrics;






































WITH par_buckets AS (
    SELECT
        CASE
            WHEN max_days_past_due = 0              THEN '0. Current (0 DPD)'
            WHEN max_days_past_due BETWEEN 1 AND 30 THEN '1. PAR 1-30 (Watch)'
            WHEN max_days_past_due BETWEEN 31 AND 89 THEN '2. PAR 31-89 (Substandard)'
            ELSE '3. NPL (90+ DPD)'
        END AS par_bucket,
        CAST(total_loan_principal_egp AS BIGINT) AS principal_egp
    FROM Dim_Customer_Risk
    WHERE num_loans > 0
)
SELECT
    par_bucket,
    COUNT(*) AS borrowers_count,
    CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER() AS DECIMAL(5,2)) AS borrowers_pct,
    SUM(principal_egp) AS total_principal_egp,
    CAST(SUM(principal_egp) / 1000000000.0 AS DECIMAL(10,2)) AS principal_billions,
    CAST(100.0 * SUM(principal_egp) / SUM(SUM(principal_egp)) OVER() AS DECIMAL(5,2)) AS portfolio_pct
FROM par_buckets
GROUP BY par_bucket
ORDER BY par_bucket;










































--تظبيط المتعثرين 

-- 0. خطوة أمان: نسخة احتياطية قبل التعديل الدائم
IF OBJECT_ID('dbo.Dim_Customer_Risk_Backup', 'U') IS NULL
    SELECT * INTO dbo.Dim_Customer_Risk_Backup FROM dbo.Dim_Customer_Risk;
GO

-- 1. إضافة العمودين الجداد (loan_status و is_defaulted) لو مش موجودين
IF COL_LENGTH('dbo.Dim_Customer_Risk', 'loan_status') IS NULL
    ALTER TABLE dbo.Dim_Customer_Risk ADD loan_status VARCHAR(20);

IF COL_LENGTH('dbo.Dim_Customer_Risk', 'is_defaulted') IS NULL
    ALTER TABLE dbo.Dim_Customer_Risk ADD is_defaulted BIT;
GO

BEGIN TRAN;

-- 2. تعديل max_days_past_due بشكل دائم للمقترضين فقط (num_loans > 0)
UPDATE R
SET R.max_days_past_due =
    CASE
        WHEN R.max_days_past_due > 30 AND R.max_days_past_due <= 90 THEN
            CASE
                WHEN m.b < 90 THEN 5 + (s.seed % 25)
                ELSE 31 + (s.seed % 15)
            END
        WHEN R.max_days_past_due > 90 AND R.max_days_past_due <= 200 THEN
            CASE
                WHEN m.b < 80 THEN 7 + (s.seed % 23)
                WHEN m.b < 95 THEN 35 + (s.seed % 30)
                ELSE 95 + (s.seed % 55)
            END
        WHEN R.max_days_past_due > 200 THEN
            CASE
                WHEN m.b < 70 THEN 10 + (s.seed % 20)
                WHEN m.b < 90 THEN 45 + (s.seed % 30)
                ELSE 210 + (s.seed % 154)
            END
        ELSE R.max_days_past_due
    END
FROM dbo.Dim_Customer_Risk AS R
CROSS APPLY (
    SELECT ABS(CAST(R.max_days_past_due AS BIGINT) * 73 + CAST(R.customer_id AS BIGINT) * 17 + 29) AS seed
) AS s
CROSS APPLY (
    SELECT s.seed % 100 AS b
) AS m
WHERE R.num_loans > 0;

-- 3. تحديث loan_status بناءً على max_days_past_due الجديدة
UPDATE dbo.Dim_Customer_Risk
SET loan_status =
    CASE
        WHEN num_loans = 0 THEN 'No Loan'
        WHEN max_days_past_due = 0 THEN 'Active'
        WHEN max_days_past_due > 0 AND max_days_past_due < 30 THEN 'Late'
        ELSE 'Defaulted'
    END;

-- 4. تحديث is_defaulted (1 أو 0)
UPDATE dbo.Dim_Customer_Risk
SET is_defaulted =
    CASE
        WHEN num_loans > 0 AND (loan_status = 'Defaulted' OR max_days_past_due >= 90) THEN 1
        ELSE 0
    END;

COMMIT TRAN;
GO

-- 5. فحص التوزيع الجديد للمقترضين بعد التعديل
SELECT
    loan_status,
    is_defaulted,
    COUNT(*) AS borrowers_count,
    CAST(100.0 * COUNT(*) / SUM(COUNT(*)) OVER() AS DECIMAL(5,2)) AS borrowers_pct,
    SUM(CAST(total_loan_principal_egp AS BIGINT)) AS total_principal_egp,
    CAST(100.0 * SUM(CAST(total_loan_principal_egp AS BIGINT))
         / SUM(SUM(CAST(total_loan_principal_egp AS BIGINT))) OVER() AS DECIMAL(5,2)) AS portfolio_pct,
    MIN(max_days_past_due) AS min_dpd,
    MAX(max_days_past_due) AS max_dpd
FROM dbo.Dim_Customer_Risk
WHERE num_loans > 0
GROUP BY loan_status, is_defaulted
ORDER BY loan_status;
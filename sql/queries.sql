-- ============================================================
-- 广告 A/B 实验 · SQL 查询集（SQLite 方言，CTE + 窗口函数）
--
-- 表：marketing_ab（每行一名用户）
--   列："user id"、"test group"（ad / psa）、converted（0/1）、
--       "total ads"（累计曝光次数）、"most ads day"、"most ads hour"
--
-- 说明：
--   Q1-Q2 对应 Notebook 第 1 步的口径检查与分组汇总；
--   Q3-Q7 是切片对比与曝光集中度分析的 SQL 版本，结果与
--   Notebook 第 3 节一致（同样本、同口径）。
--
-- 运行：python sql/run_queries.py
-- ============================================================


-- Q1 数据质量校验：总行数、唯一用户数、缺失 ID、重复行数
WITH audit AS (
    SELECT COUNT(*)                     AS rows_total,
           COUNT("user id")             AS rows_with_id,
           COUNT(DISTINCT "user id")    AS unique_users,
           COUNT(*) - COUNT("user id")  AS missing_ids
    FROM marketing_ab
)
SELECT rows_total,
       rows_with_id,
       unique_users,
       missing_ids,
       rows_total - unique_users AS duplicate_rows
FROM audit;


-- Q2 分组汇总：用户数、转化数、转化率、流量占比
--    用窗口函数 SUM(COUNT(*)) OVER () 求全量用户数，再算各组占比
SELECT "test group"                                   AS variant,
       COUNT(*)                                       AS users,
       SUM(converted)                                 AS conversions,
       ROUND(AVG(converted), 6)                       AS cvr,
       ROUND(100.0 * COUNT(*) / SUM(COUNT(*)) OVER (), 2) AS share_pct
FROM marketing_ab
GROUP BY "test group"
ORDER BY variant;


-- Q3 按“曝光最多的星期”切片：两组转化率、差值（百分点）与差值排名
--    CTE 分层 + 条件聚合（CASE WHEN）+ 窗口排名（RANK）
WITH by_day AS (
    SELECT "most ads day" AS day,
           SUM(CASE WHEN "test group" = 'ad'  THEN 1 ELSE 0 END)         AS ad_users,
           SUM(CASE WHEN "test group" = 'ad'  THEN converted ELSE 0 END) AS ad_conversions,
           SUM(CASE WHEN "test group" = 'psa' THEN 1 ELSE 0 END)         AS psa_users,
           SUM(CASE WHEN "test group" = 'psa' THEN converted ELSE 0 END) AS psa_conversions
    FROM marketing_ab
    GROUP BY "most ads day"
),
rates AS (
    SELECT day,
           ad_users, ad_conversions, psa_users, psa_conversions,
           ROUND(100.0 * ad_conversions  / ad_users,  3) AS ad_cvr_pct,
           ROUND(100.0 * psa_conversions / psa_users, 3) AS psa_cvr_pct,
           ROUND(100.0 * (1.0 * ad_conversions / ad_users
                        - 1.0 * psa_conversions / psa_users), 3) AS diff_pp
    FROM by_day
)
SELECT day,
       ad_users, psa_users,
       ad_cvr_pct, psa_cvr_pct, diff_pp,
       RANK() OVER (ORDER BY diff_pp DESC) AS diff_rank
FROM rates
ORDER BY diff_rank;


-- Q4 按“曝光最多的小时”切片：组间差值最高的 5 个小时
--    窗口函数 ROW_NUMBER + 外层层过滤 Top N
WITH by_hour AS (
    SELECT "most ads hour" AS hour,
           SUM(CASE WHEN "test group" = 'ad'  THEN 1 ELSE 0 END)         AS ad_users,
           SUM(CASE WHEN "test group" = 'ad'  THEN converted ELSE 0 END) AS ad_conversions,
           SUM(CASE WHEN "test group" = 'psa' THEN 1 ELSE 0 END)         AS psa_users,
           SUM(CASE WHEN "test group" = 'psa' THEN converted ELSE 0 END) AS psa_conversions
    FROM marketing_ab
    GROUP BY "most ads hour"
),
rates AS (
    SELECT hour,
           ad_users, psa_users,
           ROUND(100.0 * ad_conversions  / ad_users,  3) AS ad_cvr_pct,
           ROUND(100.0 * psa_conversions / psa_users, 3) AS psa_cvr_pct,
           ROUND(100.0 * (1.0 * ad_conversions / ad_users
                        - 1.0 * psa_conversions / psa_users), 3) AS diff_pp
    FROM by_hour
),
ranked AS (
    SELECT rates.*, ROW_NUMBER() OVER (ORDER BY diff_pp DESC) AS rn
    FROM rates
)
SELECT rn, hour, ad_users, psa_users, ad_cvr_pct, psa_cvr_pct, diff_pp
FROM ranked
WHERE rn <= 5
ORDER BY rn;


-- Q5 按累计曝光次数分段：两组转化率与差值（CASE 分桶 + 条件聚合）
WITH banded AS (
    SELECT CASE
               WHEN "total ads" <= 4  THEN '1–4'
               WHEN "total ads" <= 13 THEN '5–13'
               WHEN "total ads" <= 27 THEN '14–27'
               WHEN "total ads" <= 57 THEN '28–57'
               ELSE '58+'
           END AS exposure_band,
           CASE
               WHEN "total ads" <= 4  THEN 1
               WHEN "total ads" <= 13 THEN 2
               WHEN "total ads" <= 27 THEN 3
               WHEN "total ads" <= 57 THEN 4
               ELSE 5
           END AS band_order,
           "test group" AS variant,
           converted
    FROM marketing_ab
),
agg AS (
    SELECT band_order, exposure_band,
           SUM(CASE WHEN variant = 'ad'  THEN 1 ELSE 0 END)         AS ad_users,
           SUM(CASE WHEN variant = 'ad'  THEN converted ELSE 0 END) AS ad_conversions,
           SUM(CASE WHEN variant = 'psa' THEN 1 ELSE 0 END)         AS psa_users,
           SUM(CASE WHEN variant = 'psa' THEN converted ELSE 0 END) AS psa_conversions
    FROM banded
    GROUP BY band_order, exposure_band
)
SELECT exposure_band,
       ad_users, psa_users,
       ROUND(100.0 * ad_conversions  / ad_users,  3) AS ad_cvr_pct,
       ROUND(100.0 * psa_conversions / psa_users, 3) AS psa_cvr_pct,
       ROUND(100.0 * (1.0 * ad_conversions / ad_users
                    - 1.0 * psa_conversions / psa_users), 3) AS diff_pp
FROM agg
ORDER BY band_order;


-- Q6 曝光十分位：每组按累计曝光从高到低分成 10 档（NTILE）
--    观察高曝光用户的转化集中程度
WITH deciles AS (
    SELECT "test group", converted, "total ads",
           NTILE(10) OVER (
               PARTITION BY "test group" ORDER BY "total ads" DESC
           ) AS exposure_decile
    FROM marketing_ab
)
SELECT "test group"                    AS variant,
       exposure_decile,
       COUNT(*)                        AS users,
       MIN("total ads")                AS min_ads,
       MAX("total ads")                AS max_ads,
       SUM(converted)                  AS conversions,
       ROUND(100.0 * AVG(converted), 3) AS cvr_pct
FROM deciles
GROUP BY "test group", exposure_decile
ORDER BY variant, exposure_decile;


-- Q7 曝光分段的用户与转化累计占比（窗口函数累计求和，帕累托视角）
WITH banded AS (
    SELECT CASE
               WHEN "total ads" <= 4  THEN 1
               WHEN "total ads" <= 13 THEN 2
               WHEN "total ads" <= 27 THEN 3
               WHEN "total ads" <= 57 THEN 4
               ELSE 5
           END AS band_order,
           CASE
               WHEN "total ads" <= 4  THEN '1–4'
               WHEN "total ads" <= 13 THEN '5–13'
               WHEN "total ads" <= 27 THEN '14–27'
               WHEN "total ads" <= 57 THEN '28–57'
               ELSE '58+'
           END AS exposure_band,
           converted
    FROM marketing_ab
),
agg AS (
    SELECT band_order, exposure_band,
           COUNT(*)       AS users,
           SUM(converted) AS conversions
    FROM banded
    GROUP BY band_order, exposure_band
)
SELECT exposure_band,
       users,
       conversions,
       ROUND(100.0 * conversions / users, 3) AS cvr_pct,
       ROUND(100.0 * SUM(users)       OVER (ORDER BY band_order)
                   / SUM(users)       OVER (), 2) AS cum_user_pct,
       ROUND(100.0 * SUM(conversions) OVER (ORDER BY band_order)
                   / SUM(conversions) OVER (), 2) AS cum_conv_pct
FROM agg
ORDER BY band_order;

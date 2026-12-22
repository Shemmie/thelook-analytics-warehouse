-- The average is worked out before the filters, so the first days on the
-- chart still have a full 28 days behind them.
-- Newest first, because Metabase shows at most 2,000 rows: without a filter
-- it is the oldest days that should be cut off.
with trend as (
    select
        order_date,
        net_revenue,
        round(avg(net_revenue) over (
            order by order_date rows between 27 preceding and current row
        ), 2) as average_28_days
    from marts.agg_daily_revenue
)

select *
from trend
where true
    [[and format_date('%Y', order_date) = {{year}}]]
    [[and format_date('%B', order_date) = {{month}}]]
order by order_date desc
